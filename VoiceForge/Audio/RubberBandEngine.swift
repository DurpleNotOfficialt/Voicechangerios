import AVFoundation
import os
import RubberBand

/// FIFO circular por canal, sin reservas de memoria en el hilo de audio.
final class ChannelRing {
    let capacity: Int
    private var buffers: [UnsafeMutablePointer<Float>]
    private(set) var count = 0
    private var read = 0

    init(channels: Int, capacity: Int) {
        let size = max(capacity, 1024)
        self.capacity = size
        self.buffers = (0..<channels).map { _ in
            let pointer = UnsafeMutablePointer<Float>.allocate(capacity: size)
            pointer.initialize(repeating: 0, count: size)
            return pointer
        }
    }

    deinit {
        buffers.forEach { $0.deallocate() }
    }

    func reset() {
        count = 0
        read = 0
    }

    /// Cuántos frames caben todavía.
    func writable(_ frames: Int) -> Int {
        min(frames, capacity - count)
    }

    func write(channel: Int, from source: UnsafePointer<Float>, frames: Int, startOffset: Int) {
        guard channel < buffers.count else { return }
        var w = (self.read + startOffset) % capacity
        for index in 0..<frames {
            buffers[channel][w] = source[index]
            w += 1
            if w == capacity { w = 0 }
        }
    }

    func commit(_ frames: Int) {
        count = min(capacity, count + frames)
    }

    /// Copia al destino y rellena con ceros lo que falte.
    @discardableResult
    func pull(channel: Int, into destination: UnsafeMutablePointer<Float>, frames: Int) -> Int {
        guard channel < buffers.count else {
            for index in 0..<frames { destination[index] = 0 }
            return 0
        }
        let available = min(frames, self.count)
        var r = self.read
        for index in 0..<available {
            destination[index] = buffers[channel][r]
            r += 1
            if r == capacity { r = 0 }
        }
        for index in available..<frames { destination[index] = 0 }
        return available
    }

    func advance(_ frames: Int) {
        let taken = min(frames, self.count)
        self.read = (self.read + taken) % capacity
        count -= taken
    }
}

/// Valores de `RubberBandOptions` (evita depender de cómo importe Swift el enum C).
private enum RubberBandConstant {
    static let processRealTime: RubberBandOptions = 0x0000_0001
    static let transientsCrisp: RubberBandOptions = 0x0000_0000
    static let transientsMixed: RubberBandOptions = 0x0000_0100
    static let transientsSmooth: RubberBandOptions = 0x0000_0200
    static let phaseLaminar: RubberBandOptions = 0x0000_0000
    static let phaseIndependent: RubberBandOptions = 0x0000_2000
}

/// Audio Unit en proceso para Rubber Band (modo tiempo real).
final class RubberBandAU: AUAudioUnit {

    struct Pending {
        var semitones: Double = 0
        var formant: Double = 1
        var transients: Int = 1
        var phase: Int = 0
        var reset: Bool = false
    }

    static let componentDescription = AudioComponentDescription(
        componentType: UInt32(kAudioUnitType_Effect),
        componentSubType: 0x72626E64,          // 'rbnd'
        componentManufacturer: 0x56664F72,     // 'VfOr'
        componentFlags: 0,
        componentFlagsMask: 0
    )

    private let channels = 2
    private var inputBus: AUAudioUnitBus!
    private var outputBus: AUAudioUnitBus!
    private var inputBusArray: AUAudioUnitBusArray!
    private var outputBusArray: AUAudioUnitBusArray!

    private var state: OpaquePointer?
    private var ring: ChannelRing?
    private var scratch: [UnsafeMutablePointer<Float>] = []
    private var scratchCapacity = 0
    private var inputPointers: UnsafeMutablePointer<UnsafePointer<Float>?>?
    private var outputPointers: UnsafeMutablePointer<UnsafeMutablePointer<Float>?>?

    private let pending = OSAllocatedUnfairLock(initialState: Pending())
    private var appliedSemitones: Double = .nan
    private var appliedFormant: Double = .nan
    private var appliedTransients: Int = -1
    private var appliedPhase: Int = -1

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
    func configure(semitones: Double, formant: Double, transients: Int, phase: Int) {
        pending.withLock { state in
            state.semitones = semitones
            state.formant = formant
            state.transients = transients
            state.phase = phase
        }
    }

    func requestReset() {
        pending.withLock { $0.reset = true }
    }

    override func allocateRenderResources() throws {
        try super.allocateRenderResources()

        let sampleRate = outputBus.format.sampleRate
        let maxFrames = max(Int(maximumFramesToRender), 4096)

        state = rubberband_new(UInt32(sampleRate), UInt32(channels),
                               RubberBandConstant.processRealTime,
                               1.0, 1.0)
        if let state {
            rubberband_set_max_process_size(state, UInt32(maxFrames))
        }

        scratchCapacity = maxFrames * 8
        ring = ChannelRing(channels: channels, capacity: scratchCapacity)
        scratch = (0..<channels).map { _ in
            UnsafeMutablePointer<Float>.allocate(capacity: self.scratchCapacity)
        }
        inputPointers = UnsafeMutablePointer<UnsafePointer<Float>?>.allocate(capacity: channels)
        outputPointers = UnsafeMutablePointer<UnsafeMutablePointer<Float>?>.allocate(capacity: channels)

        appliedSemitones = .nan
        appliedFormant = .nan
        appliedTransients = -1
        appliedPhase = -1
    }

    override func deallocateRenderResources() {
        if let state { rubberband_delete(state) }
        state = nil
        ring = nil
        scratch.forEach { $0.deallocate() }
        scratch = []
        inputPointers?.deallocate()
        outputPointers?.deallocate()
        inputPointers = nil
        outputPointers = nil
        super.deallocateRenderResources()
    }

    override func reset() {
        if let state { rubberband_reset(state) }
        ring?.reset()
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
        guard let state, let ring, frames > 0 else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        guard buffers.count > 0 else { return }

        var channelPointers: [UnsafeMutablePointer<Float>] = []
        for index in 0..<min(channels, buffers.count) {
            guard let data = buffers[index].mData else { return }
            channelPointers.append(data.assumingMemoryBound(to: Float.self))
        }
        guard channelPointers.count == channels else {
            // Mono u otro formato: no procesamos, dejamos pasar la señal.
            return
        }

        applyPendingParameters(state: state)

        for channel in 0..<channels {
            inputPointers?[channel] = UnsafePointer(channelPointers[channel])
        }
        rubberband_process(state, inputPointers, UInt32(frames), 0)

        let available = max(0, Int(rubberband_available(state)))
        let take = min(available, scratchCapacity)
        if take > 0 {
            for channel in 0..<channels {
                outputPointers?[channel] = scratch[channel]
            }
            let retrieved = Int(rubberband_retrieve(state, outputPointers, UInt32(take)))
            if retrieved > 0 {
                let writable = ring.writable(retrieved)
                if writable > 0 {
                    for channel in 0..<channels {
                        ring.write(channel: channel,
                                   from: UnsafePointer(scratch[channel]),
                                   frames: writable,
                                   startOffset: ring.count)
                    }
                    ring.commit(writable)
                }
            }
        }

        for channel in 0..<channels {
            ring.pull(channel: channel, into: channelPointers[channel], frames: frames)
        }
        ring.advance(frames)
    }

    private func applyPendingParameters(state: OpaquePointer) {
        let values = pending.withLock { current -> Pending in
            var copy = current
            current.reset = false
            return copy
        }

        if values.reset {
            rubberband_reset(state)
            ring?.reset()
            appliedSemitones = .nan
            appliedFormant = .nan
        }
        if values.semitones != appliedSemitones {
            let ratio = pow(2.0, values.semitones / 12.0)
            rubberband_set_pitch_scale(state, ratio)
            appliedSemitones = values.semitones
        }
        if values.formant != appliedFormant {
            rubberband_set_formant_scale(state, max(0.25, min(4.0, values.formant)))
            appliedFormant = values.formant
        }
        if values.transients != appliedTransients {
            let option: RubberBandOptions
            switch values.transients {
            case 0: option = RubberBandConstant.transientsSmooth
            case 2: option = RubberBandConstant.transientsCrisp
            default: option = RubberBandConstant.transientsMixed
            }
            rubberband_set_transients_option(state, option)
            appliedTransients = values.transients
        }
        if values.phase != appliedPhase {
            let option = values.phase == 0
                ? RubberBandConstant.phaseLaminar
                : RubberBandConstant.phaseIndependent
            rubberband_set_phase_option(state, option)
            appliedPhase = values.phase
        }
    }
}

// MARK: - Fábrica

enum RubberBandFactory {

    /// Crea el nodo de Rubber Band ya registrado en el proceso.
    static func makeNode() -> AVAudioNode {
        AUAudioUnit.registerSubclass(RubberBandAU.self,
                                     as: RubberBandAU.componentDescription,
                                     name: "VoiceForge RubberBand",
                                     version: .max)

        let semaphore = DispatchSemaphore(value: 0)
        var unit: AVAudioUnit?

        AVAudioUnit.instantiate(with: RubberBandAU.componentDescription) { node, _ in
            unit = node
            semaphore.signal()
        }

        // Nunca bloqueamos para siempre: si el AU no responde en 3 s, paso transparente.
        if semaphore.wait(timeout: .now() + 3) == .timedOut {
            NSLog("VoiceForge: timeout registrando RubberBandAU")
        }

        if let unit {
            return unit
        }

        // Nunca dejamos la cadena sin nodo: EQ transparente.
        let fallback = AVAudioUnitEQ(numberOfBands: 1)
        fallback.bands[0].bypass = true
        return fallback
    }

    static func configure(_ node: AVAudioNode, semitones: Double, formant: Double, transients: Int, phase: Int) {
        guard let unit = node as? AVAudioUnit,
              let au = unit.auAudioUnit as? RubberBandAU else { return }
        au.configure(semitones: semitones, formant: formant, transients: transients, phase: phase)
    }
}
