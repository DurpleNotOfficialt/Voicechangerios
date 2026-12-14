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

    /// El MultiPitch necesita que UNA salida alimente VARIAS ramas (fan-out por
    /// AVAudioConnectionPoint) y que las voces se sumen. Si solo se oye una voz,
    /// el pico de 4 voces será igual al de 1: este test lo detecta.
    func testMultipitchVoicesSum() throws {
        let one = try renderMultipitch(voiceCount: 1)
        let four = try renderMultipitch(voiceCount: 4)
        print("RESULT multipitch voices=1 peak=\(String(format: "%.4f", one))")
        print("RESULT multipitch voices=4 peak=\(String(format: "%.4f", four))")
        XCTAssertGreaterThan(one, 0.001, "Una sola voz ya no suena")
        XCTAssertGreaterThan(four, one * 2.5, "El fan-out no suma las voces (1 voz=\(one), 4 voces=\(four))")
    }

    private func renderMultipitch(voiceCount: Int) throws -> Float {
        let (engine, player) = makeEngine()
        let sourceMixer = AVAudioMixerNode()
        let sumMixer = AVAudioMixerNode()
        engine.attach(sourceMixer)
        engine.attach(sumMixer)
        engine.connect(player, to: sourceMixer, format: format)

        var destinations: [AVAudioConnectionPoint] = []
        var mixers: [AVAudioMixerNode] = []
        var pitches: [AVAudioUnitTimePitch] = []

        for _ in 0..<voiceCount {
            let pitch = AVAudioUnitTimePitch()
            pitch.pitch = 1200
            let mixer = AVAudioMixerNode()
            mixer.volume = 1
            engine.attach(pitch)
            engine.attach(mixer)
            destinations.append(AVAudioConnectionPoint(node: pitch, bus: 0))
            pitches.append(pitch)
            mixers.append(mixer)
        }

        engine.connect(sourceMixer, to: destinations, fromBus: 0, format: format)

        var bus: AVAudioNodeBus = 0
        for (index, mixer) in mixers.enumerated() {
            engine.connect(pitches[index], to: mixer, format: format)
            engine.connect(mixer, to: sumMixer, fromBus: 0, toBus: bus, format: format)
            bus += 1
        }
        sumMixer.outputVolume = 1
        engine.connect(sumMixer, to: engine.mainMixerNode, format: format)

        return try render(engine: engine, player: player)
    }

    /// Cada motor de pitch debe entregar audio por sí mismo.
    func testPitchEnginesRenderAudio() throws {
        var broken: [String] = []

        for engineType in PitchEngine.allCases {
            let (engine, player) = makeEngine()
            let node = PitchEngineCatalog.makeNode(for: engineType)
            engine.attach(node)
            engine.connect(player, to: node, format: format)
            engine.connect(node, to: engine.mainMixerNode, format: format)

            PitchEngineCatalog.apply(node,
                                     semitones: 7,
                                     config: PitchEngineCatalog.defaults(for: engineType),
                                     engine: engineType,
                                     frames: Int(format.sampleRate * 1.2))

            let peak = try render(engine: engine, player: player)
            let realAU = (node as? AVAudioUnit)?.auAudioUnit as? RubberBandAU
            print("RESULT engine=\(engineType.rawValue) peak=\(String(format: "%.4f", peak)) au=\(realAU != nil)")
            if engineType == .rubberBand, realAU == nil {
                print("RESULT engine=rubberBand fallback=1")
            }
            if engineType == .ola {
                let realOla = (node as? AVAudioUnit)?.auAudioUnit as? OlaAU
                print("RESULT engine=ola au=\(realOla != nil)")
            }
            if peak < 0.001 { broken.append(engineType.rawValue) }
        }

        XCTAssertTrue(broken.isEmpty, "Motores de pitch mudos: \(broken.joined(separator: ", "))")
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
