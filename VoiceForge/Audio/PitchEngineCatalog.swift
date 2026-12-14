import AVFoundation
import AudioToolbox
import AudioKit
import SoundpipeAudioKit

/// Motores de pitch disponibles para cada voz del MultiPitch.
enum PitchEngine: String, Codable, CaseIterable, Identifiable {
    case timePitch
    case newPitch
    case granular
    case ola
    case rubberBand

    var id: String { rawValue }
}

struct PitchEngineSpec {
    let title: String
    let shortTitle: String
    let detail: String
    let unitName: String
    /// Configuración propia del motor (se muestra al elegirlo).
    let parameters: [EffectParameterSpec]
    let make: () -> AVAudioNode
    let apply: (AVAudioNode, Double, [String: Double], Int) -> Void
}

enum PitchEngineCatalog {

    static func spec(for engine: PitchEngine) -> PitchEngineSpec {
        specs[engine] ?? specs[.timePitch]!
    }

    static func defaults(for engine: PitchEngine) -> [String: Double] {
        spec(for: engine).parameters.reduce(into: [String: Double]()) { result, spec in
            result[spec.id] = spec.defaultValue
        }
    }

    static func makeNode(for engine: PitchEngine) -> AVAudioNode {
        spec(for: engine).make()
    }

    static func apply(_ node: AVAudioNode, semitones: Double, config: [String: Double],
                      engine: PitchEngine, frames: Int = 0) {
        spec(for: engine).apply(node, semitones, config, frames)
    }

    // MARK: - Motores

    private static let specs: [PitchEngine: PitchEngineSpec] = [

        // Apple AVAudioUnitTimePitch: el caballo de batalla, mejor para voz.
        .timePitch: PitchEngineSpec(
            title: "TimePitch (Apple)",
            shortTitle: "TimePitch",
            detail: "AVAudioUnitTimePitch. Cambia el tono sin tocar la duración. Overlap alto = más suave, más CPU.",
            unitName: "AVAudioUnitTimePitch",
            parameters: [
                akSpec("overlap", "Overlap", 3...32, 8, akInt)
            ],
            make: { AVAudioUnitTimePitch() },
            apply: { node, semitones, config, _ in
                guard let unit = node as? AVAudioUnitTimePitch else { return }
                unit.rate = 1
                unit.pitch = Float(max(-2400, min(2400, semitones * 100)))
                unit.overlap = Float(max(3, min(32, config["overlap"] ?? 8)))
            }
        ),

        // Apple NewTimePitch (vía AudioKit): otro algoritmo de Apple, con peak locking.
        .newPitch: PitchEngineSpec(
            title: "NewPitch (Apple)",
            shortTitle: "NewPitch",
            detail: "AUNewTimePitch de Apple. Peak locking mantiene los formantes al subir el tono.",
            unitName: "AUNewTimePitch",
            parameters: [
                akSpec("overlap", "Overlap", 3...32, 8, akInt),
                akSpec("peakLock", "Peak lock", 0...1, 0, akPct)
            ],
            make: { NewPitch(Mixer()).avAudioNode },
            apply: { node, semitones, config, _ in
                guard let audioUnit = (node as? AVAudioUnit)?.audioUnit else { return }
                let cents = Float(max(-2400, min(2400, semitones * 100)))
                let overlap = Float(max(3, min(32, config["overlap"] ?? 8)))
                let peakLock = Float(max(0, min(1, config["peakLock"] ?? 0)))
                AudioUnitSetParameter(audioUnit, UInt32(kNewTimePitchParam_Pitch), kAudioUnitScope_Global, 0, cents, 0)
                AudioUnitSetParameter(audioUnit, UInt32(kNewTimePitchParam_Overlap), kAudioUnitScope_Global, 0, overlap, 0)
                AudioUnitSetParameter(audioUnit, UInt32(kNewTimePitchParam_EnablePeakLocking), kAudioUnitScope_Global, 0, peakLock, 0)
            }
        ),

        // Soundpipe PitchShifter: pitch granular con ventana y crossfade.
        .granular: PitchEngineSpec(
            title: "Granular (Soundpipe)",
            shortTitle: "Granular",
            detail: "PitchShifter de Soundpipe. Ventana grande = más estable; crossfade controla el cruce entre granos.",
            unitName: "AudioKit · PitchShifter",
            parameters: [
                akSpec("windowSize", "Ventana", 128...4096, 1024, akInt),
                akSpec("crossfade", "Crossfade", 32...2048, 512, akInt)
            ],
            make: { PitchShifter(Mixer()).avAudioNode },
            apply: { node, semitones, config, _ in
                AudioKitCatalog.apply(node, values: [
                    "shift": semitones,
                    "windowSize": config["windowSize"] ?? 1024,
                    "crossfade": config["crossfade"] ?? 512,
                    "dryWetMix": 1
                ])
            }
        ),

        // Rubber Band: librería C++ de Particular Programs, embebida como paquete SPM.
        .rubberBand: PitchEngineSpec(
            title: "Rubber Band",
            shortTitle: "RubberBand",
            detail: "Rubber Band 3.3 en modo tiempo real, vía AU propio. Controla la preservación de formantes y el tipo de transitorios.",
            unitName: "Rubber Band · AU",
            parameters: [
                akSpec("formant", "Formantes", 0.5...2.0, 1.0, akPlain),
                akSpec("transients", "Transitorios", 0...2, 1, { value in
                    switch Int(value.rounded()) {
                    case 0: return "suaves"
                    case 2: return "nítidos"
                    default: return "mixtos"
                    }
                }),
                akSpec("phase", "Fase", 0...1, 0, { value in
                    Int(value.rounded()) == 0 ? "laminar" : "independiente"
                })
            ],
            make: { RubberBandFactory.makeNode() },
            apply: { node, semitones, config, _ in
                RubberBandFactory.configure(node,
                                            semitones: semitones,
                                            formant: config["formant"] ?? 1.0,
                                            transients: Int((config["transients"] ?? 1).rounded()),
                                            phase: Int((config["phase"] ?? 0).rounded()))
            }
        ),

        // OLA: réplica del motor de Logo Editing Pro (@audio/shift-ola), en AU propio.
        .ola: PitchEngineSpec(
            title: "OLA (Logo Editing Pro)",
            shortTitle: "OLA",
            detail: "Estiramiento overlap-add sin búsqueda de similitud y remuestreo sinc de 8 lóbulos, igual que el motor OLA de Logo Editing Pro. Ventana grande = más estable; salto pequeño = más cruces y sonido más «metálico».",
            unitName: "OLA · AU (Logo Editing Pro)",
            parameters: [
                akSpec("frameSize", "Tamaño de ventana", 512...4096, 2048, akInt),
                akSpec("hopSize", "Salto", 64...512, 512, akInt)
            ],
            make: { OlaFactory.makeNode() },
            apply: { node, semitones, config, frames in
                OlaFactory.configure(node,
                                     semitones: semitones,
                                     frameSize: config["frameSize"] ?? 2048,
                                     hopSize: config["hopSize"] ?? 512,
                                     frames: frames)
            }
        )
    ]
}
