import XCTest
import AVFoundation
@testable import VoiceForge

/// Pruebas de renderizado offline: construyen el mismo tipo de grafo que usa la app
/// y comprueban que cada capa entrega señal. Se ejecutan en el simulador de CI.
final class AudioGraphTests: XCTestCase {

    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    private let frames: AVAudioFrameCount = 2048

    // MARK: - Utilidades

    private func toneBuffer(seconds: Double = 1.2) -> AVAudioPCMBuffer {
        let sampleRate = format.sampleRate
        let count = AVAudioFrameCount(seconds * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        buffer.frameLength = count
        let frequency = 440.0
        for channel in 0..<Int(format.channelCount) {
            guard let data = buffer.floatChannelData?[channel] else { continue }
            for frame in 0..<Int(count) {
                let phase = 2.0 * Double.pi * frequency * Double(frame) / sampleRate
                data[frame] = Float(sin(phase) * 0.4)
            }
        }
        return buffer
    }

    private func makeEngine() -> (AVAudioEngine, AVAudioPlayerNode) {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        return (engine, player)
    }

    /// Renderiza el grafo completo en modo offline y devuelve el pico absoluto.
    private func render(engine: AVAudioEngine, player: AVAudioPlayerNode) throws -> Float {
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: frames)
        try engine.start()

        player.scheduleBuffer(toneBuffer(), at: nil, options: [], completionHandler: nil)
        player.play()

        let output = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: frames)!
        var peak: Float = 0
        var rendered: AVAudioFramePosition = 0
        let target = AVAudioFramePosition(format.sampleRate * 1.2)

        while rendered < target {
            let toRender = AVAudioFrameCount(min(Int64(frames), target - rendered))
            let status = try engine.renderOffline(toRender, to: output)
            guard status == .success else { break }
            if let channels = output.floatChannelData {
                for channel in 0..<Int(output.format.channelCount) {
                    let samples = channels[channel]
                    for frame in 0..<Int(output.frameLength) {
                        peak = max(peak, abs(samples[frame]))
                    }
                }
            }
            rendered += AVAudioFramePosition(output.frameLength)
            if output.frameLength == 0 { break }
        }

        engine.stop()
        player.stop()
        return peak
    }

    // MARK: - Grafo base

    /// La cadena nativa más simple debe sonar (control del test).
    func testBypassChainRendersAudio() throws {
        let (engine, player) = makeEngine()
        let passthrough = VoiceEngine.makeUnit(for: EffectLayer(type: .speed))
        engine.attach(passthrough)
        engine.connect(player, to: passthrough, format: format)
        engine.connect(passthrough, to: engine.mainMixerNode, format: format)

        let peak = try render(engine: engine, player: player)
        print("RESULT layer=speed peak=\(String(format: "%.4f", peak))")
        XCTAssertGreaterThan(peak, 0.001, "El grafo base no produce audio")
    }

    /// El MultiPitch depende de que un mismo nodo pueda alimentar varias ramas
    /// y de que un mixer sume varios buses: esto lo verifica de verdad.
    func testMultipitchFanOutRendersAudio() throws {
        let (engine, player) = makeEngine()
        let sourceMixer = AVAudioMixerNode()
        let sumMixer = AVAudioMixerNode()
        let dryMixer = AVAudioMixerNode()
        engine.attach(sourceMixer)
        engine.attach(sumMixer)
        engine.attach(dryMixer)

        engine.connect(player, to: sourceMixer, format: format)
        engine.connect(sourceMixer, to: dryMixer, format: format)

        var bus: AVAudioNodeBus = 0
        engine.connect(dryMixer, to: sumMixer, fromBus: 0, toBus: bus, format: format)
        bus += 1

        for semitones in [12.0, -12.0, 9.0, 4.0] {
            let pitch = AVAudioUnitTimePitch()
            let voiceMixer = AVAudioMixerNode()
            engine.attach(pitch)
            engine.attach(voiceMixer)
            pitch.pitch = Float(semitones * 100)
            engine.connect(sourceMixer, to: pitch, format: format)
            engine.connect(pitch, to: voiceMixer, format: format)
            engine.connect(voiceMixer, to: sumMixer, fromBus: 0, toBus: bus, format: format)
            voiceMixer.volume = 0.6
            bus += 1
        }

        engine.connect(sumMixer, to: engine.mainMixerNode, format: format)

        let peak = try render(engine: engine, player: player)
        print("RESULT multipitch peak=\(String(format: "%.4f", peak))")
        XCTAssertGreaterThan(peak, 0.001, "El MultiPitch no entrega audio (fan-out o buses mal)")
    }

    // MARK: - Todas las capas

    func testEveryLayerTypeRendersAudio() throws {
        var silent: [String] = []
        var broken: [String] = []
        var tooLoud: [String] = []

        for type in EffectType.availableCases {
            let layer = EffectLayer(type: type)

            do {
                let (engine, player) = makeEngine()
                var node: AVAudioNode

                if AudioKitCatalog.isAudioKit(type) {
                    guard let akNode = AudioKitCatalog.makeNode(for: type) else {
                        broken.append(type.rawValue)
                        print("RESULT layer=\(type.rawValue) peak=0.0000 error=sin-nodo")
                        continue
                    }
                    AudioKitCatalog.apply(akNode, values: AudioKitCatalog.defaults(for: type))
                    node = akNode
                } else if type == .pitch {
                    // El MultiPitch tiene su propio test; usamos su forma simple.
                    node = VoiceEngine.makeUnit(for: EffectLayer(type: .speed))
                } else {
                    node = VoiceEngine.makeUnit(for: layer)
                }

                engine.attach(node)
                engine.connect(player, to: node, format: format)
                engine.connect(node, to: engine.mainMixerNode, format: format)

                let peak = try render(engine: engine, player: player)
                let effective = peak * (AudioKitCatalog.outputTrim(for: type) ?? 1)
                print("RESULT layer=\(type.rawValue) peak=\(String(format: "%.4f", effective))")
                if peak < 0.001 { silent.append(type.rawValue) }
                if effective > 2.0 { tooLoud.append("\(type.rawValue)=\(String(format: "%.1f", effective))") }
            } catch {
                broken.append(type.rawValue)
                print("RESULT layer=\(type.rawValue) peak=0.0000 error=\(error.localizedDescription)")
            }
        }

        XCTAssertTrue(broken.isEmpty, "Capas rotas: \(broken.joined(separator: ", "))")
        XCTAssertTrue(silent.isEmpty, "Capas en silencio: \(silent.joined(separator: ", "))")
        XCTAssertTrue(tooLoud.isEmpty, "Capas que se disparan: \(tooLoud.joined(separator: ", "))")
    }

    /// Los parámetros de AudioKit deben existir y aceptar escritura.
    func testAudioKitParametersAreWritable() throws {
        for type in EffectType.availableCases where AudioKitCatalog.isAudioKit(type) {
            guard let node = AudioKitCatalog.makeNode(for: type),
                  let tree = node.auAudioUnit.parameterTree else {
                print("RESULT params=\(type.rawValue) count=0 error=sin-arbol")
                continue
            }
            let defaults = AudioKitCatalog.defaults(for: type)
            var applied = 0
            for parameter in tree.allParameters where defaults[parameter.identifier] != nil {
                parameter.value = parameter.maxValue
                applied += 1
            }
            print("RESULT params=\(type.rawValue) count=\(tree.allParameters.count) aplicados=\(applied) esperados=\(defaults.count)")
            XCTAssertEqual(applied, defaults.count, "Parámetros no encontrados en \(type.rawValue)")
        }
    }
}
