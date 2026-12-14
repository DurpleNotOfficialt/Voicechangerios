import Foundation
import AVFoundation
import AudioToolbox
import Combine
import SwiftUI
import UIKit

struct RecordingItem: Identifiable, Hashable {
    let url: URL
    let createdAt: Date
    let duration: TimeInterval

    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

/**
 Motor de audio de VoiceForge.

 Grafo:

 ```
 AVAudioEngine.inputNode ───┐
                            ├─► sourceMixer ─► [capa 0] ─► [capa 1] ─► … ─► mainMixer ─► salida
 AVAudioPlayerNode ─────────┘
 ```

 - La cadena se reconstruye solo cuando cambia la *estructura* (orden, ids, activas).
 - Cuando lo único que cambia son parámetros, se aplican en caliente sin cortar el audio.
 - Una única "tap" al final de la cadena alimenta el medidor de nivel y la grabación.
 */
final class VoiceEngine: ObservableObject {
    /// Formato interno de la cadena: 44.1 kHz mono Float32.
    /// Los mixers se encargan de convertir desde/hacia el hardware.
    static let chainFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    static let maxLayers = 12
    static let maxVoices = 8

    private static let storageKey = "voiceforge.layers.v1"
    private static let audioKitKey = "voiceforge.audiokit.enabled"

    // MARK: - Estado observable

    @Published var layers: [EffectLayer] = []
    @Published var isMonitoring = false
    @Published var isRecording = false
    @Published var recordingStartedAt: Date?
    @Published var level: Double = 0
    @Published var recordings: [RecordingItem] = []
    @Published var importedFileName: String?
    @Published var isPlayingImported = false

    /// Interruptor de emergencia: deja la app solo con los efectos nativos.
    @Published var audioKitEnabled: Bool {
        didSet {
            UserDefaults.standard.set(audioKitEnabled, forKey: Self.audioKitKey)
            guard audioKitEnabled != oldValue, builtSignature != nil else { return }
            rebuildChain(enabled: enabledLayers)
        }
    }

    /// Notas del motor (capas omitidas, fallos de unidades…).
    @Published var audioNotes: [String] = []
    @Published var lastErrorMessage: String?

    @Published var alertTitle = "Aviso"
    @Published var alertMessage = ""
    @Published var showAlert = false

    var activeLayerCount: Int { layers.filter { $0.isEnabled }.count }

    /// Capas que forman parte del grafo: activas y con su unidad disponible.
    private var enabledLayers: [EffectLayer] {
        layers.filter { layer in
            guard layer.isEnabled, layer.type.isAvailable else { return false }
            return audioKitEnabled || !AudioKitCatalog.isAudioKit(layer.type)
        }
    }

    // MARK: - Grafo de audio

    private let engine = AVAudioEngine()
    private let sourceMixer = AVAudioMixerNode()
    private let playerNode = AVAudioPlayerNode()

    /// Nodos que forman una capa de la cadena. Algunas capas son compuestas
    /// (el MultiPitch, por ejemplo, abre una rama por voz y las vuelve a mezclar).
    private final class Stage {
        let id: UUID
        let type: EffectType
        var nodes: [AVAudioNode] = []
        var unit: AVAudioUnit?
        var audioKitNode: AVAudioNode?
        var voiceNodes: [AVAudioNode] = []
        var voiceMixers: [AVAudioMixerNode] = []
        var sumMixer: AVAudioMixerNode?
        var dryMixer: AVAudioMixerNode?
        var exit: AVAudioNode?

        init(id: UUID, type: EffectType) {
            self.id = id
            self.type = type
        }
    }

    private var stages: [Stage] = []
    private var builtSignature: String?
    private var tapNode: AVAudioNode?
    private var hasMeterTap = false

    private var audioFile: AVAudioFile?
    private var currentRecordingURL: URL?

    private var importedFile: AVAudioFile?
    private var importedURL: URL?

    private var isSessionConfigured = false
    private var observers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()

    private var wantsAudio = false
    private var isRebuilding = false
    private var configurationRetries = 0

    private var lastMeterUpdate: CFAbsoluteTime = 0
    private var smoothedLevel: Double = 0

    /// Evita recargar el preset en cada tick de un slider.
    private var appliedReverbPresets: [UUID: Int] = [:]
    private var appliedDistortionPresets: [UUID: Int] = [:]

    // MARK: - Ciclo de vida

    init() {
        layers = Self.loadLayers()
        audioKitEnabled = UserDefaults.standard.object(forKey: Self.audioKitKey) as? Bool ?? true

        engine.attach(sourceMixer)
        engine.attach(playerNode)

        loadRecordings()
        observeAudioSession()

        $layers
            .dropFirst()
            .sink { [weak self] newValue in
                self?.layersDidChange(newValue)
            }
            .store(in: &cancellables)
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        if engine.isRunning { engine.stop() }
    }

    // MARK: - Gestión de capas

    func addLayer(_ type: EffectType) {
        guard type.isAvailable else {
            report("Efecto no disponible", "\(type.title) no está disponible en este dispositivo.")
            return
        }
        guard layers.count < Self.maxLayers else {
            report("Límite de capas", "Puedes tener hasta \(Self.maxLayers) capas en la cadena. Elimina o combina capas para seguir experimentando.")
            return
        }
        layers.append(EffectLayer(type: type))
    }

    func duplicateLayer(_ id: UUID) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        guard layers.count < Self.maxLayers else {
            report("Límite de capas", "Has alcanzado el máximo de \(Self.maxLayers) capas.")
            return
        }
        var copy = layers[index]
        copy.id = UUID()
        layers.insert(copy, at: index + 1)
    }

    func deleteLayer(_ id: UUID) {
        layers.removeAll { $0.id == id }
    }

    func deleteLayers(at offsets: IndexSet) {
        layers.remove(atOffsets: offsets)
    }

    func moveLayers(from source: IndexSet, to destination: Int) {
        layers.move(fromOffsets: source, toOffset: destination)
    }

    func clearAll() {
        layers.removeAll()
    }

    /// Devuelve la capa a sus valores por defecto conservando id y nombre.
    func resetLayerParameters(_ id: UUID) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        let name = layers[index].name
        let isEnabled = layers[index].isEnabled
        var fresh = EffectLayer(id: id, type: layers[index].type)
        fresh.name = name
        fresh.isEnabled = isEnabled
        layers[index] = fresh
    }

    // MARK: - Monitoreo en vivo

    func toggleMonitoring() {
        if isMonitoring {
            stopAudio()
        } else {
            startMonitoring()
        }
    }

    func startMonitoring() {
        guard !isMonitoring else { return }
        requestMicPermission { [weak self] granted in
            guard let self else { return }
            guard granted else {
                self.report(
                    "Micrófono bloqueado",
                    "VoiceForge necesita el micrófono para transformar tu voz. Actívalo en Ajustes › VoiceForge › Micrófono."
                )
                return
            }
            do {
                try self.activateSession()
                _ = self.connectInput()
                self.ensureChainBuilt()
                try self.startEngine()
                self.isMonitoring = true
                self.wantsAudio = true
                self.configurationRetries = 0
            } catch {
                self.report("No pudimos iniciar el audio", error.localizedDescription)
                self.stopAudio()
            }
        }
    }

    // MARK: - Grabación

    func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        guard !isRecording else { return }
        requestMicPermission { [weak self] granted in
            guard let self else { return }
            guard granted else {
                self.report(
                    "Micrófono bloqueado",
                    "Para grabar necesitamos acceso al micrófono. Actívalo en Ajustes › VoiceForge › Micrófono."
                )
                return
            }
            do {
                try self.activateSession()
                _ = self.connectInput()
                self.ensureChainBuilt()
                try self.startEngine()
                try self.beginWriting()
                self.isMonitoring = true
                self.wantsAudio = true
                self.isRecording = true
                self.recordingStartedAt = Date()
                self.configurationRetries = 0
                self.setIdleTimerDisabled(true)
            } catch {
                self.report("No se pudo empezar a grabar", error.localizedDescription)
            }
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        recordingStartedAt = nil
        audioFile = nil
        currentRecordingURL = nil
        setIdleTimerDisabled(false)
        loadRecordings()
    }

    func stopAudio() {
        if isRecording { stopRecording() }
        stopImportedPlayback()
        if engine.isRunning { engine.stop() }
        isMonitoring = false
        wantsAudio = false
        level = 0
        smoothedLevel = 0
        setIdleTimerDisabled(false)
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func setIdleTimerDisabled(_ disabled: Bool) {
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = disabled
        }
    }

    // MARK: - Audio importado

    func importAudio(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let destination = try Self.copyImportedFile(url)

            // Audio normal (m4a, mp3, wav, aiff…)
            if let file = try? AVAudioFile(forReading: destination) {
                finishImport(file: file, url: destination)
                return
            }

            // Si no se puede leer, puede ser un vídeo: extraemos su pista de audio.
            note("«\(destination.lastPathComponent)» no es audio directo; probando extracción de vídeo…")
            Self.extractAudioTrack(from: destination) { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let extracted):
                    do {
                        let file = try AVAudioFile(forReading: extracted)
                        self.finishImport(file: file, url: extracted)
                        self.note("Audio extraído del vídeo: \(extracted.lastPathComponent)")
                    } catch {
                        self.report("Vídeo sin audio utilizable", error.localizedDescription)
                    }
                case .failure(let error):
                    self.report("No se pudo importar", "El archivo no es audio legible ni un vídeo con pista de audio. \(error.localizedDescription)")
                }
            }
        } catch {
            report("No se pudo importar el audio", error.localizedDescription)
        }
    }

    private func finishImport(file: AVAudioFile, url: URL) {
        do {
            stopImportedPlayback()
            engine.disconnectNodeOutput(playerNode)
            engine.connect(playerNode, to: sourceMixer, format: file.processingFormat)

            // El archivo se registra ANTES de configurar la cadena: los motores que
            // replican un procesado de archivo completo (OLA) necesitan su duración.
            importedFile = file
            importedURL = url
            importedFileName = url.lastPathComponent
            isPlayingImported = false

            try activateSession()
            ensureChainBuilt()
            applyParameters()
            try startEngine()
        } catch {
            report("No se pudo preparar el archivo", error.localizedDescription)
        }
    }

    /// Extrae la primera pista de audio de un vídeo a un `.m4a` temporal.
    static func extractAudioTrack(from url: URL, completion: @escaping (Result<URL, Error>) -> Void) {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            completion(.failure(ImportError.noAudioTrack))
            return
        }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("voiceforge-video-\(UUID().uuidString).m4a")

        session.outputURL = output
        session.outputFileType = .m4a
        session.exportAsynchronously {
            DispatchQueue.main.async {
                switch session.status {
                case .completed:
                    completion(.success(output))
                case .cancelled:
                    completion(.failure(ImportError.cancelled))
                default:
                    completion(.failure(session.error ?? ImportError.noAudioTrack))
                }
            }
        }
    }

    enum ImportError: LocalizedError {
        case noAudioTrack
        case cancelled

        var errorDescription: String? {
            switch self {
            case .noAudioTrack: return "El vídeo no tiene pista de audio o no se puede convertir."
            case .cancelled: return "La extracción se canceló."
            }
        }
    }

    func toggleImportedPlayback() {
        guard let file = importedFile else { return }

        if isPlayingImported {
            playerNode.stop()
            isPlayingImported = false
            return
        }

        do {
            try activateSession()
            ensureChainBuilt()
            try startEngine()

            playerNode.stop()
            playerNode.scheduleFile(file, at: nil) { [weak self] in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if !self.playerNode.isPlaying {
                        self.isPlayingImported = false
                    }
                }
            }
            playerNode.play()
            isPlayingImported = true
            wantsAudio = true
        } catch {
            report("No se pudo reproducir el audio", error.localizedDescription)
        }
    }

    func clearImported() {
        stopImportedPlayback()
        engine.disconnectNodeOutput(playerNode)
        importedFile = nil
        importedURL = nil
        importedFileName = nil
    }

    private func stopImportedPlayback() {
        if playerNode.isPlaying { playerNode.stop() }
        isPlayingImported = false
    }

    // MARK: - Grabaciones

    func refreshRecordings() {
        loadRecordings()
    }

    func deleteRecording(_ item: RecordingItem) {
        try? FileManager.default.removeItem(at: item.url)
        loadRecordings()
    }

    private func loadRecordings() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: Self.recordingsDirectory,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var items: [RecordingItem] = []
        for url in urls where url.pathExtension.lowercased() == "m4a" {
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            var duration: TimeInterval = 0
            if let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 {
                duration = Double(file.length) / file.processingFormat.sampleRate
            }
            items.append(RecordingItem(url: url, createdAt: created, duration: duration))
        }
        recordings = items.sorted { $0.createdAt > $1.createdAt }
    }

    private func beginWriting() throws {
        let url = Self.recordingsDirectory.appendingPathComponent(Self.newRecordingName())
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Self.chainFormat.sampleRate,
            AVNumberOfChannelsKey: Int(Self.chainFormat.channelCount),
            AVEncoderBitRateKey: 192_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        let file = try AVAudioFile(
            forWriting: url,
            settings: settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        audioFile = file
        currentRecordingURL = url
    }

    // MARK: - Alertas

    func report(_ title: String, _ message: String) {
        DispatchQueue.main.async {
            self.alertTitle = title
            self.alertMessage = message
            self.showAlert = true
            self.lastErrorMessage = "\(title): \(message)"
            self.audioNotes.append("\(title): \(message)")
        }
    }

    /// Registra una nota del motor sin mostrar alerta.
    func note(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.audioNotes.append(text)
            if self.audioNotes.count > 60 {
                self.audioNotes.removeFirst(self.audioNotes.count - 60)
            }
        }
    }

    /// Rehace el grafo desde cero (lo usa el panel de diagnóstico).
    func restartChain() {
        guard !isRecording else {
            report("Grabando", "Detén la grabación antes de reiniciar la cadena.")
            return
        }
        audioNotes.removeAll()
        builtSignature = nil
        rebuildChain(enabled: enabledLayers)
        note("Cadena reconstruida a mano.")
    }

    // MARK: - Tono de prueba

    /// Reproduce un barrido de prueba por la cadena, sin micrófono.
    /// Sirve para saber si el problema está en el micrófono o en los efectos.
    func playTestTone() {
        do {
            try activateSession()
            ensureChainBuilt()
            try startEngine()

            let buffer = Self.makeTestTone(format: Self.chainFormat, seconds: 3.0)
            stopImportedPlayback()
            engine.disconnectNodeOutput(playerNode)
            engine.connect(playerNode, to: sourceMixer, format: buffer.format)
            playerNode.stop()
            playerNode.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
            playerNode.play()
            wantsAudio = true
            note("Tono de prueba reproducido por la cadena.")
        } catch {
            report("No se pudo reproducir el tono", error.localizedDescription)
        }
    }

    static func makeTestTone(format: AVAudioFormat, seconds: Double) -> AVAudioPCMBuffer {
        let sampleRate = format.sampleRate
        let count = AVAudioFrameCount(seconds * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) ?? AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1)!
        buffer.frameLength = count

        var phase = 0.0
        for frame in 0..<Int(count) {
            let time = Double(frame) / sampleRate
            let progress = time / seconds
            let frequency = 140.0 + (900.0 * progress)
            phase += 2.0 * Double.pi * frequency / sampleRate
            let tremolo = 0.75 + 0.25 * sin(2.0 * Double.pi * 3.0 * time)
            let sample = Float(sin(phase) * 0.35 * tremolo)

            for channel in 0..<Int(format.channelCount) {
                buffer.floatChannelData?[channel][frame] = sample
            }
        }
        return buffer
    }

    // MARK: - Diagnóstico

    func diagnosticsReport() -> String {
        let session = AVAudioSession.sharedInstance()
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"

        var lines: [String] = []
        lines.append("VoiceForge \(version) (\(build)) · \(UIDevice.current.model) · iOS \(UIDevice.current.systemVersion)")
        lines.append("")
        lines.append("MOTOR")
        lines.append("  running: \(engine.isRunning)")
        lines.append("  monitoreo: \(isMonitoring) · grabando: \(isRecording) · importado sonando: \(isPlayingImported)")
        lines.append("  cadena: \(Int(Self.chainFormat.sampleRate)) Hz · \(Self.chainFormat.channelCount) ch")
        lines.append("  firma: \(builtSignature ?? "sin construir")")
        lines.append("  capas: \(layers.count) total · \(enabledLayers.count) en el grafo · AudioKit \(audioKitEnabled ? "on" : "off")")
        lines.append("")
        lines.append("SESIÓN")
        lines.append("  categoría: \(session.category.rawValue) · modo: \(session.mode.rawValue)")
        lines.append("  \(Int(session.sampleRate)) Hz · IO \(String(format: "%.1f", session.ioBufferDuration * 1000)) ms")
        lines.append("  salida: \(session.currentRoute.outputs.map(\.portType.rawValue).joined(separator: ","))")
        lines.append("  entrada: \(session.currentRoute.inputs.map(\.portType.rawValue).joined(separator: ","))")
        lines.append("")
        lines.append("NODOS")
        if engine.isRunning {
            lines.append("  input: \(Self.describe(engine.inputNode))")
        }
        for (index, stage) in stages.enumerated() {
            let names = stage.nodes.map { String(describing: type(of: $0)) }.joined(separator: " → ")
            let exit = stage.exit.map { Self.describe($0) } ?? "sin salida"
            lines.append("  [\(index)] \(stage.type.rawValue) \(exit)")
            lines.append("        \(names)")
        }
        lines.append("  mainMixer: \(Self.describe(engine.mainMixerNode))")
        lines.append("  tap: \(hasMeterTap ? "instalada" : "ninguna")")
        lines.append("")
        lines.append("AUDIOKIT")
        lines.append("  prueba manual: \(AudioKitCatalog.statusText)")
        if let error = lastErrorMessage {
            lines.append("")
            lines.append("ÚLTIMO ERROR")
            lines.append("  \(error)")
        }
        if !audioNotes.isEmpty {
            lines.append("")
            lines.append("NOTAS")
            for note in audioNotes.suffix(25) {
                lines.append("  · \(note)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func describe(_ node: AVAudioNode) -> String {
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return "[sin formato]" }
        return "[\(Int(format.sampleRate)) Hz · \(format.channelCount) ch]"
    }

    // MARK: - Cambios en las capas

    private func layersDidChange(_ newLayers: [EffectLayer]) {
        Self.saveLayers(newLayers)

        let enabled = newLayers.filter { $0.isEnabled && $0.type.isAvailable }
        let signature = Self.signature(enabled)

        // Si la cadena aún no se ha construido, se hará al arrancar el motor.
        guard let built = builtSignature else { return }

        if signature != built {
            rebuildChain(enabled: enabled)
        } else {
            applyParameters()
        }
    }

    // MARK: - Construcción de la cadena

    private func ensureChainBuilt() {
        let enabled = enabledLayers
        if builtSignature != Self.signature(enabled) {
            rebuildChain(enabled: enabled)
        }
    }

    private func rebuildChain(enabled: [EffectLayer]) {
        guard !isRebuilding else { return }
        isRebuilding = true
        defer { isRebuilding = false }

        let wasRunning = engine.isRunning
        if wasRunning { engine.stop() }

        removeMeterTap()
        detachStages()

        engine.disconnectNodeOutput(sourceMixer)

        // Los presets se vuelven a aplicar sobre los nodos recién creados.
        appliedReverbPresets.removeAll()
        appliedDistortionPresets.removeAll()

        let format = Self.chainFormat
        var upstream: AVAudioNode = sourceMixer
        var newStages: [Stage] = []

        for layer in enabled {
            let stage = Stage(id: layer.id, type: layer.type)
            newStages.append(stage)
            upstream = build(layer: layer, stage: stage, upstream: upstream, format: format)
        }
        stages = newStages

        let exitFormat = upstream.outputFormat(forBus: 0)
        if exitFormat.sampleRate > 0, exitFormat.channelCount > 0 {
            engine.connect(upstream, to: engine.mainMixerNode, format: format)
        } else {
            note("La cadena quedó sin formato válido; se conecta la señal seca para no dejarte sin audio.")
            engine.connect(sourceMixer, to: engine.mainMixerNode, format: format)
        }

        builtSignature = Self.signature(enabled)
        applyParameters()
        installMeterTap(on: upstream)

        if wasRunning {
            do {
                try startEngine()
            } catch {
                isMonitoring = false
                report("Audio detenido", "No pudimos reiniciar el motor de audio: \(error.localizedDescription)")
            }
        }
    }

    private func detachStages() {
        for stage in stages {
            for node in stage.nodes {
                engine.disconnectNodeOutput(node)
            }
        }
        for stage in stages {
            for node in stage.nodes {
                engine.detach(node)
            }
        }
        stages.removeAll()
    }

    /// Construye una capa y devuelve el nodo del que cuelga la siguiente.
    private func build(layer: EffectLayer,
                       stage: Stage,
                       upstream: AVAudioNode,
                       format: AVAudioFormat) -> AVAudioNode {
        if layer.type == .pitch {
            return buildMultiPitch(layer: layer, stage: stage, upstream: upstream, format: format)
        }

        if AudioKitCatalog.isAudioKit(layer.type) {
            if let akNode = AudioKitCatalog.makeNode(for: layer.type) {
                engine.attach(akNode)
                stage.nodes = [akNode]
                stage.audioKitNode = akNode
                engine.connect(upstream, to: akNode, format: format)

                // Algunos filtros resonantes pueden dispararse: llevan un trim de salida.
                if let trim = AudioKitCatalog.outputTrim(for: layer.type) {
                    let trimMixer = AVAudioMixerNode()
                    engine.attach(trimMixer)
                    trimMixer.outputVolume = trim
                    stage.nodes.append(trimMixer)
                    engine.connect(akNode, to: trimMixer, format: format)
                    stage.exit = trimMixer
                    return trimMixer
                }

                stage.exit = akNode
                return akNode
            }
            // Nunca cortamos el audio: si la unidad no se puede crear, paso transparente.
            let passthrough = Self.makePassthrough()
            engine.attach(passthrough)
            stage.nodes = [passthrough]
            stage.exit = passthrough
            engine.connect(upstream, to: passthrough, format: format)
            note("La capa «\(layer.type.title)» no se pudo crear; se saltó sin cortar el audio.")
            return passthrough
        }

        let unit = Self.makeUnit(for: layer)
        engine.attach(unit)
        stage.nodes = [unit]
        stage.unit = unit
        stage.exit = unit
        engine.connect(upstream, to: unit, format: format)
        return unit
    }

    /// MultiPitch: N voces en paralelo, cada una con su propio TimePitch,
    /// su nivel y su paneo, más la señal seca. Todo se suma en un mixer.
    private func buildMultiPitch(layer: EffectLayer,
                                 stage: Stage,
                                 upstream: AVAudioNode,
                                 format: AVAudioFormat) -> AVAudioNode {
        let sumMixer = AVAudioMixerNode()
        let dryMixer = AVAudioMixerNode()
        engine.attach(sumMixer)
        engine.attach(dryMixer)
        stage.sumMixer = sumMixer
        stage.dryMixer = dryMixer
        stage.nodes.append(contentsOf: [sumMixer, dryMixer])

        let voices = Array(layer.voices.prefix(Self.maxVoices))

        // Nodos de cada voz (cada una con SU motor de pitch).
        var destinations: [AVAudioConnectionPoint] = [AVAudioConnectionPoint(node: dryMixer, bus: 0)]
        var buses: [AVAudioNode] = []

        for voice in voices {
            let node = PitchEngineCatalog.makeNode(for: voice.engine)
            let voiceMixer = AVAudioMixerNode()
            engine.attach(node)
            engine.attach(voiceMixer)
            stage.nodes.append(contentsOf: [node, voiceMixer])
            stage.voiceNodes.append(node)
            stage.voiceMixers.append(voiceMixer)
            destinations.append(AVAudioConnectionPoint(node: node, bus: 0))
            buses.append(voiceMixer)
        }

        // Fan-out correcto: UNA salida hacia VARIAS entradas a la vez.
        engine.connect(upstream, to: destinations, fromBus: 0, format: format)

        // Suma de todas las ramas en buses distintos.
        var bus: AVAudioNodeBus = 0
        engine.connect(dryMixer, to: sumMixer, fromBus: 0, toBus: bus, format: format)
        bus += 1
        for voiceMixer in buses {
            engine.connect(voiceMixer, to: sumMixer, fromBus: 0, toBus: bus, format: format)
            bus += 1
        }
        for (index, node) in stage.voiceNodes.enumerated() where index < stage.voiceMixers.count {
            engine.connect(node, to: stage.voiceMixers[index], format: format)
        }

        stage.exit = sumMixer
        return sumMixer
    }

    /// Duración del audio cargado, en frames de la cadena (0 si no se conoce).
    /// El motor OLA la usa para replicar el original al pie de la letra.
    private var takeFrames: Int {
        guard let file = importedFile, file.processingFormat.sampleRate > 0 else { return 0 }
        let seconds = Double(file.length) / file.processingFormat.sampleRate
        return max(0, Int((seconds * Self.chainFormat.sampleRate).rounded()))
    }

    private func applyMultiPitch(stage: Stage, layer: EffectLayer) {
        let voices = Array(layer.voices.prefix(Self.maxVoices))

        for (index, voice) in voices.enumerated() {
            guard index < stage.voiceNodes.count, index < stage.voiceMixers.count else { break }
            let node = stage.voiceNodes[index]
            let mixer = stage.voiceMixers[index]

            PitchEngineCatalog.apply(node, semitones: voice.semitones, config: voice.config,
                                     engine: voice.engine, frames: takeFrames)
            mixer.volume = Float(max(0, min(1, voice.level)))
            mixer.pan = Float(max(-1, min(1, voice.pan)))
        }

        stage.dryMixer?.volume = Float(max(0, min(1, layer.dryLevel)))
        stage.dryMixer?.pan = 0

        // Normaliza la suma para que 4 voces no saturen la entrada del siguiente efecto.
        let total = max(0, layer.dryLevel) + voices.reduce(0) { $0 + max(0, $1.level) }
        let gain = total > 1 ? 1 / total : 1
        stage.sumMixer?.outputVolume = Float(max(0.05, min(1, gain)))
    }

    static func makeUnit(for layer: EffectLayer) -> AVAudioUnit {
        switch layer.type {
        case .pitch:
            let unit = AVAudioUnitTimePitch()
            unit.pitch = Float(layer.pitchCents)
            unit.overlap = Float(max(3, min(32, layer.overlap)))
            unit.rate = 1
            return unit

        case .speed:
            let unit = AVAudioUnitVarispeed()
            unit.rate = Float(max(0.25, min(4, layer.rate)))
            return unit

        case .reverb:
            let unit = AVAudioUnitReverb()
            unit.loadFactoryPreset(reverbPreset(for: layer))
            unit.wetDryMix = Float(max(0, min(100, layer.wetDry)))
            return unit

        case .delay:
            let unit = AVAudioUnitDelay()
            unit.delayTime = max(0, min(2, layer.delayTime))
            unit.feedback = Float(max(-100, min(100, layer.feedback)))
            unit.lowPassCutoff = Float(max(20, min(20000, layer.cutoff)))
            unit.wetDryMix = Float(max(0, min(100, layer.wetDry)))
            return unit

        case .distortion:
            let unit = AVAudioUnitDistortion()
            unit.loadFactoryPreset(distortionPreset(for: layer))
            unit.preGain = Float(max(-80, min(20, layer.preGain)))
            unit.wetDryMix = Float(max(0, min(100, layer.wetDry)))
            return unit

        case .equalizer:
            let unit = AVAudioUnitEQ(numberOfBands: 3)
            configureEQ(unit, layer: layer)
            return unit

        case .reverbVintage:
            let description = AudioComponentDescription(
                componentType: UInt32(kAudioUnitType_Effect),
                componentSubType: UInt32(kAudioUnitSubType_Reverb2),
                componentManufacturer: UInt32(kAudioUnitManufacturer_Apple),
                componentFlags: 0,
                componentFlagsMask: 0
            )
            let unit = AVAudioUnitEffect(audioComponentDescription: description)
            applyVintageReverb(unit, layer: layer)
            return unit

        case .filter:
            let unit = AVAudioUnitEQ(numberOfBands: 1)
            configureFilter(unit, layer: layer)
            return unit

        case .compressor:
            let description = AudioComponentDescription(
                componentType: UInt32(kAudioUnitType_Effect),
                componentSubType: UInt32(kAudioUnitSubType_DynamicsProcessor),
                componentManufacturer: UInt32(kAudioUnitManufacturer_Apple),
                componentFlags: 0,
                componentFlagsMask: 0
            )
            let unit = AVAudioUnitEffect(audioComponentDescription: description)
            applyCompressor(unit, layer: layer)
            return unit

        case .limiter:
            let description = AudioComponentDescription(
                componentType: UInt32(kAudioUnitType_Effect),
                componentSubType: UInt32(kAudioUnitSubType_PeakLimiter),
                componentManufacturer: UInt32(kAudioUnitManufacturer_Apple),
                componentFlags: 0,
                componentFlagsMask: 0
            )
            let unit = AVAudioUnitEffect(audioComponentDescription: description)
            applyLimiter(unit, layer: layer)
            return unit

        default:
            // Los efectos de AudioKit se construyen en build(); esto es solo un paso transparente.
            return makePassthrough()
        }
    }

    /// Unidad transparente (un EQ de una banda en bypass) para no romper la cadena.
    private static func makePassthrough() -> AVAudioUnit {
        let eq = AVAudioUnitEQ(numberOfBands: 1)
        eq.bands[0].bypass = true
        eq.bands[0].filterType = .parametric
        eq.bands[0].frequency = 1000
        eq.bands[0].gain = 0
        return eq
    }

    private func applyParameters() {
        var byID: [UUID: EffectLayer] = [:]
        for layer in enabledLayers {
            byID[layer.id] = layer
        }

        for stage in stages {
            guard let layer = byID[stage.id] else { continue }
            if layer.type == .pitch {
                applyMultiPitch(stage: stage, layer: layer)
            } else if let akNode = stage.audioKitNode {
                AudioKitCatalog.apply(akNode, values: layer.nodeParams)
            } else if let unit = stage.unit {
                applyUnit(unit, layer: layer)
            }
        }
    }

    private func applyUnit(_ unit: AVAudioUnit, layer: EffectLayer) {
        switch unit {
            case let pitch as AVAudioUnitTimePitch:
                pitch.pitch = Float(layer.pitchCents)
                pitch.overlap = Float(max(3, min(32, layer.overlap)))
                pitch.rate = 1

            case let varispeed as AVAudioUnitVarispeed:
                varispeed.rate = Float(max(0.25, min(4, layer.rate)))

            case let reverb as AVAudioUnitReverb:
                if appliedReverbPresets[layer.id] != layer.reverbPreset {
                    reverb.loadFactoryPreset(Self.reverbPreset(for: layer))
                    appliedReverbPresets[layer.id] = layer.reverbPreset
                }
                reverb.wetDryMix = Float(max(0, min(100, layer.wetDry)))

            case let delay as AVAudioUnitDelay:
                delay.delayTime = max(0, min(2, layer.delayTime))
                delay.feedback = Float(max(-100, min(100, layer.feedback)))
                delay.lowPassCutoff = Float(max(20, min(20000, layer.cutoff)))
                delay.wetDryMix = Float(max(0, min(100, layer.wetDry)))

            case let distortion as AVAudioUnitDistortion:
                if appliedDistortionPresets[layer.id] != layer.distortionPreset {
                    distortion.loadFactoryPreset(Self.distortionPreset(for: layer))
                    appliedDistortionPresets[layer.id] = layer.distortionPreset
                }
                distortion.preGain = Float(max(-80, min(20, layer.preGain)))
                distortion.wetDryMix = Float(max(0, min(100, layer.wetDry)))

            case let eq as AVAudioUnitEQ:
                if layer.type == .filter {
                    Self.configureFilter(eq, layer: layer)
                } else {
                    Self.configureEQ(eq, layer: layer)
                }

            case let effect as AVAudioUnitEffect:
                switch layer.type {
                case .compressor:
                    Self.applyCompressor(effect, layer: layer)
                case .limiter:
                    Self.applyLimiter(effect, layer: layer)
                case .reverbVintage:
                    Self.applyVintageReverb(effect, layer: layer)
                default:
                    break
                }

            default:
                break
        }
    }

    private static func configureEQ(_ eq: AVAudioUnitEQ, layer: EffectLayer) {
        guard eq.bands.count >= 3 else { return }

        let low = eq.bands[0]
        low.filterType = .lowShelf
        low.frequency = 180
        low.gain = Float(max(-24, min(24, layer.lowGain)))
        low.bypass = false

        let mid = eq.bands[1]
        mid.filterType = .parametric
        mid.frequency = 1100
        mid.bandwidth = 1.4
        mid.gain = Float(max(-24, min(24, layer.midGain)))
        mid.bypass = false

        let high = eq.bands[2]
        high.filterType = .highShelf
        high.frequency = 4200
        high.gain = Float(max(-24, min(24, layer.highGain)))
        high.bypass = false
    }

    private static func configureFilter(_ eq: AVAudioUnitEQ, layer: EffectLayer) {
        guard let band = eq.bands.first else { return }

        switch layer.filterMode {
        case 1: band.filterType = .highPass
        case 2: band.filterType = .bandPass
        case 3: band.filterType = .resonantLowPass
        case 4: band.filterType = .resonantHighPass
        default: band.filterType = .lowPass
        }

        band.frequency = Float(max(30, min(16000, layer.cutoff)))
        band.bandwidth = Float(max(0.05, min(5, layer.resonance)))
        band.bypass = false
    }

    private static func setParameter(_ unit: AudioUnit, _ parameter: UInt32, _ value: Float) {
        _ = AudioUnitSetParameter(unit, AudioUnitParameterID(parameter), kAudioUnitScope_Global, 0, AudioUnitParameterValue(value), 0)
    }

    private static func applyCompressor(_ effect: AVAudioUnitEffect, layer: EffectLayer) {
        let unit = effect.audioUnit
        setParameter(unit, UInt32(kDynamicsProcessorParam_Threshold), Float(max(-40, min(20, layer.threshold))))
        setParameter(unit, UInt32(kDynamicsProcessorParam_HeadRoom), Float(max(0.1, min(40, layer.headroom))))
        setParameter(unit, UInt32(kDynamicsProcessorParam_AttackTime), Float(max(0.0001, min(0.2, layer.attackTime))))
        setParameter(unit, UInt32(kDynamicsProcessorParam_ReleaseTime), Float(max(0.01, min(3, layer.releaseTime))))
        setParameter(unit, UInt32(kDynamicsProcessorParam_OverallGain), Float(max(-40, min(40, layer.makeupGain))))
    }

    private static func applyLimiter(_ effect: AVAudioUnitEffect, layer: EffectLayer) {
        let unit = effect.audioUnit
        setParameter(unit, UInt32(kLimiterParam_PreGain), Float(max(-40, min(40, layer.limiterPreGain))))
        setParameter(unit, UInt32(kLimiterParam_AttackTime), Float(max(0.001, min(0.03, layer.limiterAttack))))
        setParameter(unit, UInt32(kLimiterParam_DecayTime), Float(max(0.001, min(0.06, layer.limiterDecay))))
    }

    private static func applyVintageReverb(_ effect: AVAudioUnitEffect, layer: EffectLayer) {
        let unit = effect.audioUnit
        setParameter(unit, UInt32(kReverb2Param_DryWetMix), Float(max(0, min(100, layer.wetDry))))
        setParameter(unit, UInt32(kReverb2Param_Gain), Float(max(-20, min(20, layer.makeupGain))))
        setParameter(unit, UInt32(kReverb2Param_DecayTimeAt0Hz), Float(max(0.1, min(20, layer.reverbDecay))))
        setParameter(unit, UInt32(kReverb2Param_DecayTimeAtNyquist), Float(max(0.1, min(20, layer.reverbDamping))))
        setParameter(unit, UInt32(kReverb2Param_RandomizeReflections), Float(max(0, min(100, layer.reverbRandomize))))
    }

    private static func reverbPreset(for layer: EffectLayer) -> AVAudioUnitReverbPreset {
        let index = max(0, min(PresetNames.reverb.count - 1, layer.reverbPreset))
        return AVAudioUnitReverbPreset(rawValue: index) ?? .mediumRoom
    }

    private static func distortionPreset(for layer: EffectLayer) -> AVAudioUnitDistortionPreset {
        let index = max(0, min(PresetNames.distortion.count - 1, layer.distortionPreset))
        return AVAudioUnitDistortionPreset(rawValue: index) ?? .speechRadioTower
    }

    private static func signature(_ layers: [EffectLayer]) -> String {
        layers.map { layer -> String in
            if layer.type == .pitch {
                let engines = layer.voices.map { $0.engine.rawValue }.joined(separator: ",")
                return "\(layer.id.uuidString):\(layer.type.rawValue):\(layer.voices.count):\(engines)"
            }
            return "\(layer.id.uuidString):\(layer.type.rawValue)"
        }.joined(separator: "|")
    }

    // MARK: - Medidor y tap

    private func installMeterTap(on node: AVAudioNode) {
        removeMeterTap()

        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }

        node.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            self?.processTap(buffer)
        }
        tapNode = node
        hasMeterTap = true
    }

    private func removeMeterTap() {
        if hasMeterTap, let node = tapNode {
            node.removeTap(onBus: 0)
        }
        hasMeterTap = false
        tapNode = nil
    }

    private func processTap(_ buffer: AVAudioPCMBuffer) {
        if let file = audioFile {
            try? file.write(from: buffer)
        }

        guard let channel = buffer.floatChannelData?[0] else { return }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }

        var sum: Float = 0
        for i in 0..<frames {
            let sample = channel[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frames))
        let db = 20.0 * log10(max(Double(rms), 0.0000001))
        let normalized = min(1.0, max(0.0, (db + 55.0) / 55.0))

        let now = CFAbsoluteTimeGetCurrent()
        if now - lastMeterUpdate < 0.04 { return }
        lastMeterUpdate = now

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.isMonitoring || self.isRecording || self.isPlayingImported else { return }
            self.smoothedLevel = self.smoothedLevel * 0.55 + normalized * 0.45
            self.level = self.smoothedLevel
        }
    }

    // MARK: - Sesión de audio y permisos

    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        if !isSessionConfigured {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            isSessionConfigured = true
        }
        try session.setActive(true)
    }

    @discardableResult
    private func connectInput() -> Bool {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }

        engine.disconnectNodeOutput(input)
        engine.connect(input, to: sourceMixer, format: format)
        return true
    }

    private func startEngine() throws {
        guard !engine.isRunning else { return }
        engine.prepare()
        try engine.start()
        // Algunas unidades genéricas (compresor/limitador) solo aceptan sus
        // parámetros una vez inicializadas por el motor.
        applyParameters()
        // Segunda pasada por si la unidad terminó de inicializarse después.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.applyParameters()
        }
    }

    private func requestMicPermission(_ completion: @escaping (Bool) -> Void) {
        let finish: (Bool) -> Void = { granted in
            DispatchQueue.main.async {
                completion(granted)
            }
        }

        if #available(iOS 17.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted:
                finish(true)
            case .denied:
                finish(false)
            default:
                AVAudioApplication.requestRecordPermission { granted in
                    finish(granted)
                }
            }
        } else {
            let session = AVAudioSession.sharedInstance()
            switch session.recordPermission {
            case .granted:
                finish(true)
            case .denied:
                finish(false)
            default:
                session.requestRecordPermission { granted in
                    finish(granted)
                }
            }
        }
    }

    // MARK: - Notificaciones del sistema

    private func observeAudioSession() {
        let center = NotificationCenter.default

        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            self?.handleInterruption(note)
        })

        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            self?.handleRouteChange(note)
        })

        observers.append(center.addObserver(
            forName: Notification.Name.AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.handleConfigurationChange()
        })
    }

    private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }

        switch type {
        case .began:
            if isRecording { stopRecording() }
            if engine.isRunning { engine.pause() }
        case .ended:
            let rawOptions = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            if wantsAudio, options.contains(.shouldResume) {
                try? activateSession()
                try? startEngine()
            }
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ note: Notification) {
        guard let info = note.userInfo,
              let rawReason = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else { return }

        guard wantsAudio else { return }

        if reason == .oldDeviceUnavailable, isMonitoring {
            stopAudio()
            report(
                "Monitoreo detenido",
                "Se desconectaron los auriculares. Vuelve a activar el micrófono con auriculares conectados para evitar acoples."
            )
            return
        }

        if reason == .newDeviceAvailable || reason == .oldDeviceUnavailable || reason == .override {
            handleConfigurationChange()
        }
    }

    private func handleConfigurationChange() {
        guard wantsAudio, !isRebuilding else { return }
        guard configurationRetries < 3 else { return }
        configurationRetries += 1

        isRebuilding = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else { return }
            self.isRebuilding = false
            guard self.wantsAudio else { return }

            if self.isMonitoring || self.isRecording {
                _ = self.connectInput()
            }
            self.rebuildChain(enabled: self.enabledLayers)

            do {
                try self.startEngine()
            } catch {
                self.isMonitoring = false
                self.wantsAudio = false
                self.report("Audio interrumpido", "La configuración de audio cambió y no pudimos reanudar la sesión: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Persistencia

    private static func loadLayers() -> [EffectLayer] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              var decoded = try? JSONDecoder().decode([EffectLayer].self, from: data) else {
            return []
        }

        // Migración v2.5: el MultiPitch ya no mezcla la voz original por defecto.
        let migrationKey = "voiceforge.migrated.dry0"
        if !UserDefaults.standard.bool(forKey: migrationKey) {
            for index in decoded.indices where decoded[index].type == .pitch {
                decoded[index].dryLevel = 0
            }
            UserDefaults.standard.set(true, forKey: migrationKey)
            saveLayers(decoded)
        }

        return decoded
    }

    private static func saveLayers(_ layers: [EffectLayer]) {
        guard let data = try? JSONEncoder().encode(layers) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    // MARK: - Archivos

    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
    }

    static var recordingsDirectory: URL {
        let url = documentsDirectory.appendingPathComponent("Recordings", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    private static var importsDirectory: URL {
        let url = documentsDirectory.appendingPathComponent("Imports", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    private static func newRecordingName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HH-mm-ss"
        return "VoiceForge-\(formatter.string(from: Date())).m4a"
    }

    private static func copyImportedFile(_ url: URL) throws -> URL {
        let directory = importsDirectory
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.isEmpty ? "audio" : url.pathExtension
        let destination = directory.appendingPathComponent("\(base)-\(Int(Date().timeIntervalSince1970)).\(ext)")

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }
}
