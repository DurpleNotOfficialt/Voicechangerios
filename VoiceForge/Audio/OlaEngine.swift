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

/// Réplica del motor **OLA** de Logo Editing Pro, tal como suena allí.
///
/// Es `@audio/shift-ola` sobre `@audio/stretch-wsola` con `delta = 0` —estiramiento
/// overlap-add sin búsqueda de similitud, segmentos colocados en su posición nominal—
/// seguido de un remuestreo sinc de 8 lóbulos (ventana Hann) con corte anti-alias de
/// `1/paso`. Mismos parámetros y mismos límites que la app original:
/// ventana de 512…4096 muestras (2048 por defecto) y salto de 64…512 (512 por defecto).
///
/// Detalles que se copian uno a uno del original:
/// - geometría: `H = max(2, min(S-1, salto))`, `O = min(S-H, H)`;
/// - el segmento `k` lee en `round((k·H + S/2)/ratio − S/2)`, nunca antes del inicio;
/// - los dos primeros tramos se cruzan con coseno/seno y ganancia `1/√(1+2ρ·cos·sen)`,
///   donde `ρ` es la correlación normalizada de la media de los canales;
/// - el resto del segmento se copia tal cual (el waveform no se resintetiza).
final class OlaPitch {

    private let channels: Int

    // Configuración pedida desde la interfaz.
    private var semitones: Double = 0
    private var frameSize = 2048
    private var hopSize = 512

    // Geometría derivada.
    private var frame = 2048
    private var hop = 512
    private var overlap = 512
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
    private let stretched: OlaRing
    private let scratch: UnsafeMutablePointer<Float>
    private let mean: UnsafeMutablePointer<Float>
    private let scratchCapacity: Int

    // Estado del estiramiento.
    private var k = 0
    private var cont = -1
    private var outIndex = 0

    init(sampleRate: Double, channels: Int = 2) {
        let count = max(1, channels)
        let capacity = 4096
        self.channels = count
        self.scratchCapacity = capacity
        input = OlaRing(channels: count + 1, capacity: 32768)
        stretched = OlaRing(channels: count, capacity: 16384)
        scratch = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
        scratch.initialize(repeating: 0, count: capacity)
        mean = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
        mean.initialize(repeating: 0, count: capacity)
        updateGeometry()
    }

    deinit {
        scratch.deallocate()
        mean.deallocate()
    }

    // MARK: - Configuración

    func configure(semitones: Double, window: Double, hop hopValue: Double, reset: Bool) {
        let newFrame = max(512, min(4096, Int(window.rounded())))
        let newHop = max(64, min(512, Int(hopValue.rounded())))
        let geometryChanged = newFrame != frameSize || newHop != hopSize

        self.semitones = semitones
        frameSize = newFrame
        hopSize = newHop
        updateGeometry()

        if reset || geometryChanged { self.reset() }
    }

    func reset() {
        input.reset()
        stretched.reset()
        k = 0
        cont = -1
        outIndex = 0
    }

    private func updateGeometry() {
        frame = max(4, frameSize)
        hop = max(2, min(frame - 1, hopSize))
        overlap = max(1, min(frame - hop, hop))
        ratio = pow(2.0, semitones / 12.0)
        step = ratio
        cutoff = step > 1 ? 1.0 / step : 1.0
        halfWidth = max(1, Int((8.0 / cutoff).rounded(.up)))
        dTheta = Double.pi * cutoff
        dPhi = Double.pi / Double(halfWidth)
        cosDT = cos(dTheta)
        sinDT = sin(dTheta)
        cosDP = cos(dPhi)
        sinDP = sin(dPhi)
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
            input.write(channel: 1, from: right + offset, frames: take)
            for index in 0..<take {
                mean[index] = 0.5 * (left[offset + index] + right[offset + index])
            }
            input.write(channel: 2, from: UnsafePointer(mean), frames: take)
            input.commit(take)

            offset += take
        }
    }

    /// Genera todos los segmentos que la entrada disponible permite, como hace el
    /// original mientras el audio no ha terminado (`end = ∞` durante la escritura).
    private func generate() {
        let half = 0.5 * Double(frame)
        while stretched.writable(hop) >= hop {
            let centre = (Double(k) * Double(hop) + half) / ratio
            let place = max(0, Int((centre - half).rounded()))
            if max(place, cont) + frame > input.end { return }
            emitSegment(place: place)
        }
    }

    private func emitSegment(place: Int) {
        var r = place
        var rho = 1.0

        if k == 0 {
            r = 0
        } else if place != cont {
            var xy = 0.0
            var xx = 0.0
            var yy = 0.0
            for index in 0..<overlap {
                let p = Double(input.sample(2, cont + index))
                let q = Double(input.sample(2, place + index))
                xy += p * q
                xx += p * p
                yy += q * q
            }
            rho = (xx > 0 && yy > 0) ? xy / (xx * yy).squareRoot() : 0
            rho = max(-0.5, min(1, rho))
        }

        let crossfade = k > 0 && r != cont
        for channel in 0..<channels {
            var index = 0
            if crossfade {
                let total = Double(overlap)
                for i in 0..<overlap {
                    let t = (Double(i) + 0.5) / total * Double.pi / 2
                    let cs = cos(t)
                    let sn = sin(t)
                    let gain = 1.0 / (1.0 + 2.0 * rho * cs * sn).squareRoot()
                    let a = Double(input.sample(channel, cont + i))
                    let b = Double(input.sample(channel, r + i))
                    scratch[i] = Float(gain * (cs * a + sn * b))
                }
                index = overlap
            }
            while index < hop {
                scratch[index] = input.sample(channel, r + index)
                index += 1
            }
            stretched.write(channel: channel, from: UnsafePointer(scratch), frames: hop)
        }

        stretched.commit(hop)
        cont = r + hop
        k += 1
    }

    private func render(outLeft: UnsafeMutablePointer<Float>,
                        outRight: UnsafeMutablePointer<Float>,
                        frames: Int) {
        var produced = 0
        while produced < frames {
            let position = Double(outIndex) * step
            let base = Int(position.rounded(.down))
            let fraction = position - Double(base)
            if base + halfWidth >= stretched.end { break }
            outLeft[produced] = sincValue(0, base, fraction)
            outRight[produced] = sincValue(1, base, fraction)
            outIndex += 1
            produced += 1
        }
        for index in produced..<frames {
            outLeft[index] = 0
            outRight[index] = 0
        }
    }

    private func trim() {
        let keepStretched = Int(Double(outIndex) * step) - halfWidth - 2
        stretched.trim(to: keepStretched)
        let keepInput = cont - 2 * frame - 64
        input.trim(to: keepInput)
    }

    /// Lectura sinc con ventana Hann y rotación por suma de ángulos, idéntica a
    /// `sincAccumulate` de `@audio/resample-sinc`: los taps fuera de rango se descartan y
    /// se divide entre el peso acumulado, así el borde pierde taps pero no ganancia.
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
    func configure(semitones: Double, frameSize: Double, hopSize: Double) {
        pending.withLock { state in
            state.semitones = semitones
            state.frameSize = frameSize
            state.hopSize = hopSize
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

    static func configure(_ node: AVAudioNode, semitones: Double, frameSize: Double, hopSize: Double) {
        guard let unit = node as? AVAudioUnit,
              let au = unit.auAudioUnit as? OlaAU else { return }
        au.configure(semitones: semitones, frameSize: frameSize, hopSize: hopSize)
    }
}
