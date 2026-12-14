import AVFoundation
import os

/// Anillo circular direccionable por índice absoluto: se escribe al final, se lee por
/// índice y se suelta lo viejo sin reservar memoria dentro del hilo de audio.
final class OlaRing {

    let capacity: Int
    private let mask: Int
    private var buffers: [UnsafeMutablePointer<Float>]

    /// Total de muestras escritas (índice absoluto del final).
    private(set) var end = 0
    /// Primera muestra que todavía se conserva.
    private(set) var floorIndex = 0

    init(channels: Int, capacity: Int) {
        var size = 1024
        while size < capacity { size <<= 1 }
        self.capacity = size
        self.mask = size - 1
        self.buffers = (0..<channels).map { _ in
            let pointer = UnsafeMutablePointer<Float>.allocate(capacity: size)
            pointer.initialize(repeating: 0, count: size)
            return pointer
        }
    }

    deinit {
        buffers.forEach { $0.deallocate() }
    }

    var count: Int { end - floorIndex }

    func reset() {
        end = 0
        floorIndex = 0
        for pointer in buffers { pointer.update(repeating: 0, count: capacity) }
    }

    /// Cuántos frames acepta el anillo sin pisar datos vivos.
    func writable(_ frames: Int) -> Int {
        max(0, min(frames, capacity - count))
    }

    func write(channel: Int, from source: UnsafePointer<Float>, frames: Int) {
        guard channel < buffers.count, frames > 0 else { return }
        let limit = min(frames, capacity - count)
        guard limit > 0 else { return }
        let buffer = buffers[channel]
        var w = end & mask
        for index in 0..<limit {
            buffer[w] = source[index]
            w = (w + 1) & mask
        }
    }

    func commit(_ frames: Int) {
        end += max(0, min(frames, capacity - count))
    }

    /// Abre hueco hasta `index` dejando ceros, para poder acumular encima.
    func extend(until index: Int) {
        guard index > end else { return }
        let limit = min(index, floorIndex + capacity)
        guard limit > end else { return }
        let channels = buffers.count
        var cursor = end
        while cursor < limit {
            let slot = cursor & mask
            for channel in 0..<channels { buffers[channel][slot] = 0 }
            cursor += 1
        }
        end = limit
    }

    /// Suma `value` en el índice absoluto (acumulador overlap-add). La suma se hace en
    /// doble precisión, igual que el original en JavaScript.
    @inline(__always)
    func add(channel: Int, _ index: Int, _ value: Double) {
        guard index >= floorIndex, index < end else { return }
        let slot = index & mask
        buffers[channel][slot] = Float(Double(buffers[channel][slot]) + value)
    }

    /// Muestra en el índice absoluto; fuera de lo retenido vale cero.
    @inline(__always)
    func sample(_ channel: Int, _ index: Int) -> Float {
        if index < floorIndex || index >= end { return 0 }
        return buffers[channel][index & mask]
    }

    func trim(to index: Int) {
        floorIndex = min(max(index, floorIndex), end)
    }
}

/// Réplica del motor **OLA** de Logo Editing Pro, con el mismo sonido que allí.
///
/// Es el OLA de la librería embebida en esa app: estiramiento por overlap-add con
/// ventana Hann de `frameSize` muestras, salto de análisis `salto / ratio` y salto de
/// síntesis `salto`, sin búsqueda de similitud (`delta = 0`); cada muestra se divide
/// entre la suma de ventanas que la cubren, y después un remuestreo sinc de 8 lóbulos
/// con corte anti-alias `1/paso` devuelve la señal a su duración original.
///
/// Parámetros y límites idénticos al original: ventana de 512…4096 muestras (2048 por
/// defecto) y salto de 64…512 (512 por defecto, nunca mayor que media ventana).
///
/// Como la app original procesa el archivo entero, aquí se le pasa su duración: así el
/// paso del remuestreo es el mismo `(a−1)/(l−1)` con `a = round(l·ratio)`, y el último
/// segmento se recorta igual. La salida es **muestra por muestra la misma** que la de
/// Logo Editing Pro, solo retrasada por el cebado del búfer.
final class OlaPitch {

    private let channels: Int

    // Configuración pedida desde la interfaz.
    private var semitones: Double = 0
    private var frameSize = 2048
    private var hopSize = 512

    // Geometría derivada.
    private var frame = 2048
    private var hop = 512
    private var analysisHop: Double = 512
    private var takeFrames = 0
    private var outputLimit = Int.max
    private var maxStart = Int.max
    private var ratio: Double = 1
    private var step: Double = 1
    private var cutoff: Double = 1
    private var halfWidth = 8
    private var dTheta = Double.pi
    private var dPhi = Double.pi
    private var cosDT: Double = 1
    private var sinDT: Double = 0
    private var cosDP: Double = 1
    private var sinDP: Double = 0

    private let input: OlaRing
    private let accum: OlaRing
    private let stretched: OlaRing
    private let scratch: UnsafeMutablePointer<Float>
    private let window: UnsafeMutablePointer<Float>
    private let scratchCapacity: Int
    private var windowFrame = 0

    // Estado del estiramiento.
    private var analysis: Double = 0
    private var m = 0
    private var emitted = 0
    private var outIndex = 0
    private var primed = false

    init(sampleRate: Double, channels: Int = 2) {
        let count = max(1, channels)
        let capacity = 4096
        self.channels = count
        self.scratchCapacity = capacity
        input = OlaRing(channels: count, capacity: 32768)
        accum = OlaRing(channels: count + 1, capacity: 16384)
        stretched = OlaRing(channels: count, capacity: 16384)
        scratch = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
        scratch.initialize(repeating: 0, count: capacity)
        window = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
        window.initialize(repeating: 0, count: capacity)
        updateGeometry()
    }

    deinit {
        scratch.deallocate()
        window.deallocate()
    }

    // MARK: - Configuración

    func configure(semitones: Double, window windowSize: Double, hop hopValue: Double,
                   frames: Int, reset: Bool) {
        let newFrame = max(512, min(4096, Int(windowSize.rounded())))
        // Como en el original, el salto nunca pasa de media ventana.
        let newHop = min(max(64, min(512, Int(hopValue.rounded()))), max(64, newFrame / 2))
        let newFrames = max(0, frames)
        let geometryChanged = newFrame != frameSize || newHop != hopSize || newFrames != takeFrames

        self.semitones = semitones
        frameSize = newFrame
        hopSize = newHop
        takeFrames = newFrames
        updateGeometry()

        if reset || geometryChanged { self.reset() }
    }

    func reset() {
        input.reset()
        accum.reset()
        stretched.reset()
        analysis = 0
        m = 0
        emitted = 0
        outIndex = 0
        primed = false
    }

    private func updateGeometry() {
        frame = max(4, frameSize)
        hop = max(2, min(frame / 2, hopSize))
        ratio = pow(2.0, semitones / 12.0)
        analysisHop = Double(hop) / ratio
        if takeFrames > 1 {
            // Igual que el original: `a = round(l·ratio)` y paso `(a−1)/(l−1)`.
            let stretched = max(1, Int((Double(takeFrames) * ratio).rounded()))
            outputLimit = stretched
            step = Double(stretched - 1) / Double(takeFrames - 1)
            maxStart = max(0, takeFrames - frame)
        } else {
            outputLimit = Int.max
            step = ratio
            maxStart = Int.max
        }
        cutoff = step > 1 ? 1.0 / step : 1.0
        halfWidth = max(1, Int((8.0 / cutoff).rounded(.up)))
        dTheta = Double.pi * cutoff
        dPhi = Double.pi / Double(halfWidth)
        cosDT = cos(dTheta)
        sinDT = sin(dTheta)
        cosDP = cos(dPhi)
        sinDP = sin(dPhi)
        updateWindow()
    }

    /// Ventana Hann del original: `0.5 · (1 − cos(2π·i/frame))`.
    private func updateWindow() {
        guard windowFrame != frame else { return }
        windowFrame = frame
        for index in 0..<frame {
            let phase = 2.0 * Double.pi * Double(index) / Double(frame)
            window[index] = Float(0.5 * (1 - cos(phase)))
        }
    }

    // MARK: - Proceso

    func process(left: UnsafePointer<Float>,
                 right: UnsafePointer<Float>,
                 outLeft: UnsafeMutablePointer<Float>,
                 outRight: UnsafeMutablePointer<Float>,
                 frames: Int) {
        guard frames > 0 else { return }

        writeInput(left: left, right: right, frames: frames)
        generate()
        flushStretch()
        render(outLeft: outLeft, outRight: outRight, frames: frames)
        trim()
    }

    private func writeInput(left: UnsafePointer<Float>, right: UnsafePointer<Float>, frames: Int) {
        var offset = 0
        while offset < frames {
            let free = input.writable(frames - offset)
            guard free > 0 else { return }
            let take = min(free, scratchCapacity)
            input.write(channel: 0, from: left + offset, frames: take)
            if channels > 1 { input.write(channel: 1, from: right + offset, frames: take) }
            input.commit(take)
            offset += take
        }
    }

    /// Añade todos los segmentos que la entrada disponible permite. En el original el
    /// final se conoce de antemano; en directo el flujo no tiene final, así que solo se
    /// espera a tener la ventana completa de cada segmento.
    private func generate() {
        while true {
            let ended = takeFrames > 0 && input.end >= takeFrames
            let raw = Int(analysis.rounded())
            let start = takeFrames > 0 ? min(raw, maxStart) : raw
            if !ended && start + frame > input.end { return }
            if m >= outputLimit { return }
            if !ended && m + frame - emitted > accum.capacity - 8 { return }
            // El original trunca el último segmento en `a` (longitud estirada).
            let count = outputLimit == Int.max ? frame : min(frame, outputLimit - m)
            addSegment(start: start, at: m, frames: count)
            analysis += analysisHop
            m += hop
        }
    }

    private func addSegment(start: Int, at outStart: Int, frames count: Int) {
        guard count > 0 else { return }
        accum.extend(until: outStart + count)
        let weightChannel = channels

        for index in 0..<count {
            let gain = Double(window[index])
            if gain == 0 { continue }
            for channel in 0..<channels {
                let value = Double(input.sample(channel, start + index)) * gain
                accum.add(channel: channel, outStart + index, value)
            }
            accum.add(channel: weightChannel, outStart + index, gain)
        }
    }

    /// Pasa al anillo de estiramiento las muestras ya definitivas: ninguna ventana
    /// futura puede tocarlas porque el siguiente segmento empieza en `m`.
    private func flushStretch() {
        while emitted < m {
            let free = stretched.writable(64)
            guard free > 0 else { return }
            let take = min(min(free, 64), m - emitted)
            guard take > 0 else { return }

            for channel in 0..<channels {
                for index in 0..<take {
                    let weight = accum.sample(channels, emitted + index)
                    scratch[index] = weight > 1e-8
                        ? accum.sample(channel, emitted + index) / weight
                        : 0
                }
                stretched.write(channel: channel, from: UnsafePointer(scratch), frames: take)
            }
            stretched.commit(take)
            emitted += take
        }
    }

    private func render(outLeft: UnsafeMutablePointer<Float>,
                        outRight: UnsafeMutablePointer<Float>,
                        frames: Int) {
        // Cebado: no se emite hasta tener un bloque completo de señal estirada más un
        // salto de holgura, para no sembrar ceros a mitad del flujo.
        if !primed {
            let ended = takeFrames > 0 && input.end >= takeFrames
            let target = halfWidth + Int((Double(frames) * step).rounded(.up)) + hop
            if !ended && stretched.end < target {
                for index in 0..<frames {
                    outLeft[index] = 0
                    outRight[index] = 0
                }
                return
            }
            primed = true
        }

        var produced = 0
        while produced < frames {
            let position = Double(outIndex) * step
            let base = Int(position.rounded(.down))
            let fraction = position - Double(base)
            if base + halfWidth >= stretched.end { break }
            outLeft[produced] = sincValue(0, base, fraction)
            if channels > 1 {
                outRight[produced] = sincValue(1, base, fraction)
            } else {
                outRight[produced] = outLeft[produced]
            }
            outIndex += 1
            produced += 1
        }
        for index in produced..<frames {
            outLeft[index] = 0
            outRight[index] = 0
        }
    }

    private func trim() {
        stretched.trim(to: Int(Double(outIndex) * step) - halfWidth - 2)
        accum.trim(to: emitted)
        let raw = Int(analysis.rounded())
        let nextStart = takeFrames > 0 ? min(raw, maxStart) : raw
        input.trim(to: nextStart - 4)
    }

    /// Lectura sinc con ventana Hann y rotación por suma de ángulos, idéntica a la de
    /// `@audio/resample-sinc`: los taps fuera de rango se descartan y se divide entre el
    /// peso acumulado, así el borde pierde taps pero no ganancia.
    @inline(__always)
    private func sincValue(_ channel: Int, _ base: Int, _ fraction: Double) -> Float {
        let width = Double(halfWidth)
        var x = -width + 1 - fraction
        var sinT = sin(x * dTheta)
        var cosT = cos(x * dTheta)
        var sinP = sin(x * dPhi)
        var cosP = cos(x * dPhi)
        var sum = 0.0
        var weight = 0.0
        var tap = -halfWidth + 1

        while tap <= halfWidth {
            if abs(x) < width {
                let index = base + tap
                if index >= stretched.floorIndex && index < stretched.end {
                    let theta = x * dTheta
                    let si = abs(x * cutoff) < 1e-9 ? 1.0 : sinT / theta
                    let tapWeight = si * cutoff * (0.5 + 0.5 * cosP)
                    sum += Double(stretched.sample(channel, index)) * tapWeight
                    weight += tapWeight
                }
            }
            let nextSinT = sinT * cosDT + cosT * sinDT
            cosT = cosT * cosDT - sinT * sinDT
            sinT = nextSinT
            let nextSinP = sinP * cosDP + cosP * sinDP
            cosP = cosP * cosDP - sinP * sinDP
            sinP = nextSinP
            x += 1
            tap += 1
        }

        return weight > 1e-9 ? Float(sum / weight) : 0
    }
}

/// Audio Unit en proceso para el motor OLA de Logo Editing Pro.
final class OlaAU: AUAudioUnit {

    struct Pending {
        var semitones: Double = 0
        var frameSize: Double = 2048
        var hopSize: Double = 512
        var frames: Int = 0
        var reset = false
    }

    static let componentDescription = AudioComponentDescription(
        componentType: UInt32(kAudioUnitType_Effect),
        componentSubType: 0x6F6C6170,          // 'olap'
        componentManufacturer: 0x56664F72,     // 'VfOr'
        componentFlags: 0,
        componentFlagsMask: 0
    )

    private let channels = 2
    private var inputBus: AUAudioUnitBus!
    private var outputBus: AUAudioUnitBus!
    private var inputBusArray: AUAudioUnitBusArray!
    private var outputBusArray: AUAudioUnitBusArray!

    private var pitch: OlaPitch?
    private let pending = OSAllocatedUnfairLock(initialState: Pending())

    override init(componentDescription: AudioComponentDescription,
                  options: AudioComponentInstantiationOptions = []) throws {
        try super.init(componentDescription: componentDescription, options: options)

        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: AVAudioChannelCount(channels))!
        inputBus = try AUAudioUnitBus(format: format)
        outputBus = try AUAudioUnitBus(format: format)
        inputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [inputBus])
        outputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outputBus])
    }

    override var inputBusses: AUAudioUnitBusArray { inputBusArray }
    override var outputBusses: AUAudioUnitBusArray { outputBusArray }
    override var channelCapabilities: [NSNumber]? { [2, 2] }
    override var canProcessInPlace: Bool { true }

    /// Cambios pedidos desde la interfaz (se aplican al inicio del bloque).
    func configure(semitones: Double, frameSize: Double, hopSize: Double, frames: Int) {
        pending.withLock { state in
            state.semitones = semitones
            state.frameSize = frameSize
            state.hopSize = hopSize
            state.frames = frames
        }
    }

    func requestReset() {
        pending.withLock { $0.reset = true }
    }

    override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        pitch = OlaPitch(sampleRate: outputBus.format.sampleRate, channels: channels)
    }

    override func deallocateRenderResources() {
        pitch = nil
        super.deallocateRenderResources()
    }

    override func reset() {
        pitch?.reset()
        super.reset()
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        let unmanaged = Unmanaged.passUnretained(self)
        return { actionFlags, timestamp, frameCount, _, outputData, _, pullInputBlock in
            guard let pull = pullInputBlock else { return kAudioUnitErr_NoConnection }
            let status = pull(actionFlags, timestamp, frameCount, 0, outputData)
            guard status == noErr else { return status }
            unmanaged.takeUnretainedValue().process(outputData, frames: Int(frameCount))
            return noErr
        }
    }

    // MARK: - Proceso

    private func process(_ bufferList: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        guard let pitch, frames > 0 else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard buffers.count >= channels,
              let leftData = buffers[0].mData,
              let rightData = buffers[1].mData else { return }

        let values = pending.withLock { current -> Pending in
            var copy = current
            current.reset = false
            return copy
        }
        pitch.configure(semitones: values.semitones,
                        window: values.frameSize,
                        hop: values.hopSize,
                        frames: values.frames,
                        reset: values.reset)

        let left = leftData.assumingMemoryBound(to: Float.self)
        let right = rightData.assumingMemoryBound(to: Float.self)
        pitch.process(left: UnsafePointer(left),
                      right: UnsafePointer(right),
                      outLeft: left,
                      outRight: right,
                      frames: frames)
    }
}

// MARK: - Fábrica

enum OlaFactory {

    /// Crea el nodo OLA ya registrado en el proceso.
    static func makeNode() -> AVAudioNode {
        AUAudioUnit.registerSubclass(OlaAU.self,
                                     as: OlaAU.componentDescription,
                                     name: "VoiceForge OLA",
                                     version: .max)

        let semaphore = DispatchSemaphore(value: 0)
        var unit: AVAudioUnit?

        AVAudioUnit.instantiate(with: OlaAU.componentDescription) { node, _ in
            unit = node
            semaphore.signal()
        }

        // Nunca bloqueamos para siempre: si el AU no responde en 3 s, paso transparente.
        if semaphore.wait(timeout: .now() + 3) == .timedOut {
            NSLog("VoiceForge: timeout registrando OlaAU")
        }

        if let unit {
            return unit
        }

        let fallback = AVAudioUnitEQ(numberOfBands: 1)
        fallback.bands[0].bypass = true
        return fallback
    }

    static func configure(_ node: AVAudioNode, semitones: Double, frameSize: Double,
                          hopSize: Double, frames: Int) {
        guard let unit = node as? AVAudioUnit,
              let au = unit.auAudioUnit as? OlaAU else { return }
        au.configure(semitones: semitones, frameSize: frameSize, hopSize: hopSize, frames: frames)
    }
}
