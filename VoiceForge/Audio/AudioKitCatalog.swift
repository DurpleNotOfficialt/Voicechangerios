import AVFoundation
import AudioKit
import SoundpipeAudioKit
import SwiftUI

// MARK: - Formatos de valor

func akHz(_ value: Double) -> String {
    value >= 1000 ? String(format: "%.1f kHz", value / 1000) : String(format: "%.0f Hz", value)
}

func akPct(_ value: Double) -> String {
    String(format: "%.0f%%", value * 100)
}

func akSecs(_ value: Double) -> String {
    value < 1 ? String(format: "%.0f ms", value * 1000) : String(format: "%.2f s", value)
}

func akSemis(_ value: Double) -> String {
    String(format: "%+.2f st", value)
}

func akPlain(_ value: Double) -> String {
    String(format: "%.2f", value)
}

func akInt(_ value: Double) -> String {
    String(format: "%.0f", value.rounded())
}

func akBPM(_ value: Double) -> String {
    String(format: "%.0f BPM", value)
}

// MARK: - Especificación de un parámetro

struct EffectParameterSpec: Identifiable {
    let id: String
    let label: String
    let range: ClosedRange<Double>
    let defaultValue: Double
    let format: (Double) -> String
}

private func akSpec(_ id: String,
                    _ label: String,
                    _ range: ClosedRange<Double>,
                    _ defaultValue: Double,
                    _ format: @escaping (Double) -> String) -> EffectParameterSpec {
    EffectParameterSpec(id: id, label: label, range: range, defaultValue: defaultValue, format: format)
}

// MARK: - Catálogo

/// Efectos que vienen del DSP de AudioKit / Soundpipe. Cada entrada sabe cómo
/// construir su nodo, qué parámetros expone a la interfaz y cómo resumirlos.
enum AudioKitCatalog {

    struct Entry {
        let title: String
        let summary: String
        let icon: String
        let tint: Color
        let unitName: String
        let parameters: [EffectParameterSpec]
        let summarize: ([String: Double]) -> String
        let make: () -> AVAudioNode
        /// Ganancia de salida para efectos que pueden autooscilacionar.
        var outputTrim: Float = 1
    }

    /// Ganancia de seguridad para las capas muy resonantes.
    static func outputTrim(for type: EffectType) -> Float? {
        guard let trim = entries[type]?.outputTrim, trim < 0.999 else { return nil }
        return trim
    }

    /// `true` si el tipo lo implementa AudioKit / Soundpipe.
    static func isAudioKit(_ type: EffectType) -> Bool {
        entries[type] != nil
    }

    /// Resultado de la última prueba manual de un nodo de AudioKit.
    static private(set) var statusText = "sin probar"

    /// Instancia un nodo de prueba y describe sus buses. Lo llama el diagnóstico
    /// bajo demanda: si algo fallara aquí, es mejor que pase al pulsar un botón.
    static func probe() {
        guard let entry = entries[.tremolo] ?? entries.values.first else {
            statusText = "catálogo vacío"
            return
        }
        let node = entry.make()
        let format = node.outputFormat(forBus: 0)
        let params = node.auAudioUnit.parameterTree?.allParameters.count ?? 0
        statusText = "ok · \(Int(format.sampleRate)) Hz · \(format.channelCount) ch · \(params) parámetros"
    }

    static func entry(for type: EffectType) -> Entry? {
        entries[type]
    }

    static func parameters(for type: EffectType) -> [EffectParameterSpec] {
        entry(for: type)?.parameters ?? []
    }

    static func defaults(for type: EffectType) -> [String: Double] {
        guard let entry = entry(for: type) else { return [:] }
        return entry.parameters.reduce(into: [String: Double]()) { result, spec in
            result[spec.id] = spec.defaultValue
        }
    }

    static func summarize(type: EffectType, values: [String: Double]) -> String {
        entry(for: type)?.summarize(values) ?? ""
    }

    /// Crea el nodo de AudioKit para una capa. Devuelve `nil` si el tipo es nativo.
    static func makeNode(for type: EffectType) -> AVAudioNode? {
        guard let node = entry(for: type)?.make() else { return nil }
        // AudioKit arranca sus nodos en modo bypass; aquí queremos que procesen.
        node.auAudioUnit.shouldBypassEffect = false
        return node
    }

    /// Aplica los valores guardados a los parámetros del Audio Unit.
    static func apply(_ node: AVAudioNode, values: [String: Double]) {
        guard let tree = node.auAudioUnit.parameterTree else { return }
        var lookup: [String: AUParameter] = [:]
        for parameter in tree.allParameters {
            lookup[parameter.identifier] = parameter
        }
        for (key, value) in values {
            guard let parameter = lookup[key] else { continue }
            let clamped = min(max(value, Double(parameter.minValue)), Double(parameter.maxValue))
            if abs(Double(parameter.value) - clamped) > 0.0001 {
                parameter.value = AUValue(clamped)
            }
        }
    }

    // MARK: - Entradas

    private static let entries: [EffectType: Entry] = [

        .chorus: Entry(
            title: "Chorus",
            summary: "Voces desafinadas al instante (ensemble)",
            icon: "speaker.wave.3.fill",
            tint: Color(red: 0.55, green: 0.75, blue: 1.00),
            unitName: "AudioKit · Ensemble",
            parameters: [
                akSpec("numberOfVoices", "Voces", 1...9, 3, akInt),
                akSpec("shift1", "Desafinado 1", -12...12, 0.25, akSemis),
                akSpec("shift2", "Desafinado 2", -12...12, -0.25, akSemis),
                akSpec("shift3", "Desafinado 3", -12...12, 0, akSemis),
                akSpec("dryWetMix", "Mezcla", 0...1, 0.7, akPct)
            ],
            summarize: { values in
                let voices = Int((values["numberOfVoices"] ?? 3).rounded())
                return "\(voices) voces · mezcla \(akPct(values["dryWetMix"] ?? 0.7))"
            },
            make: {
                Ensemble(Mixer(),
                         shifts: [0.25, -0.25, 0, 0, 0, 0, 0, 0, 0],
                         pans: [-0.7, 0.7, 0, 0, 0, 0, 0, 0, 0]).avAudioNode
            }
        ),

        .phaser: Entry(
            title: "Phaser",
            summary: "Barrido de notches psicodélico",
            icon: "aqi.medium",
            tint: Color(red: 0.75, green: 0.60, blue: 1.00),
            unitName: "AudioKit · Phaser",
            parameters: [
                akSpec("depth", "Profundidad", 0...1, 0.8, akPct),
                akSpec("feedback", "Realimentación", 0...1, 0.35, akPct),
                akSpec("lfoBPM", "Velocidad del barrido", 24...360, 60, akBPM),
                akSpec("notchFrequency", "Ancho del notch", 1.1...4, 1.5, akPlain),
                akSpec("dryWetMix", "Mezcla", 0...1, 1.0, akPct)
            ],
            summarize: { values in
                "barrido \(akBPM(values["lfoBPM"] ?? 60)) · prof. \(akPct(values["depth"] ?? 0.8))"
            },
            make: { Phaser(Mixer()).avAudioNode }
        ),

        .tremolo: Entry(
            title: "Tremolo",
            summary: "Volumen que late al ritmo que elijas",
            icon: "waveform.path.ecg",
            tint: Color(red: 0.40, green: 0.90, blue: 0.80),
            unitName: "AudioKit · Tremolo",
            parameters: [
                akSpec("frequency", "Frecuencia", 0.1...30, 5, akHz),
                akSpec("depth", "Profundidad", 0...1, 0.7, akPct)
            ],
            summarize: { values in
                "\(akHz(values["frequency"] ?? 5)) · \(akPct(values["depth"] ?? 0.7))"
            },
            make: { Tremolo(Mixer()).avAudioNode }
        ),

        .vibrato: Entry(
            title: "Vibrato",
            summary: "Tono que ondula como una cinta vieja",
            icon: "arrow.left.and.right",
            tint: Color(red: 0.45, green: 0.85, blue: 0.95),
            unitName: "AudioKit · Vibrato",
            parameters: [
                akSpec("speed", "Velocidad", 0.1...20, 5, akHz),
                akSpec("depth", "Profundidad", 0...12, 0.5, akSemis)
            ],
            summarize: { values in
                "\(akHz(values["speed"] ?? 5)) · \(akSemis(values["depth"] ?? 0.5))"
            },
            make: { Vibrato(Mixer()).avAudioNode }
        ),

        .autoWah: Entry(
            title: "Auto-Wah",
            summary: "Filtro que sigue la dinámica de tu voz",
            icon: "mouth.fill",
            tint: Color(red: 1.00, green: 0.70, blue: 0.35),
            unitName: "AudioKit · AutoWah",
            parameters: [
                akSpec("wah", "Barrido", 0...1, 0.6, akPct),
                akSpec("mix", "Mezcla", 0...1, 1.0, akPct),
                akSpec("amplitude", "Sensibilidad", 0...1, 0.1, akPct)
            ],
            summarize: { values in
                "barrido \(akPct(values["wah"] ?? 0.6)) · sens. \(akPct(values["amplitude"] ?? 0.1))"
            },
            make: { AutoWah(Mixer()).avAudioNode }
        ),

        .bitcrusher: Entry(
            title: "Bitcrusher",
            summary: "Lo-fi: pocos bits y sample rate bajo",
            icon: "square.grid.3x3.fill",
            tint: Color(red: 1.00, green: 0.45, blue: 0.70),
            unitName: "AudioKit · BitCrusher",
            parameters: [
                akSpec("bitDepth", "Bits", 1...24, 6, akInt),
                akSpec("sampleRate", "Sample rate", 500...44100, 8000, akHz),
                akSpec("dryWetMix", "Mezcla", 0...1, 1.0, akPct)
            ],
            summarize: { values in
                "\(akInt(values["bitDepth"] ?? 6)) bits · \(akHz(values["sampleRate"] ?? 8000))"
            },
            make: { BitCrusher(Mixer()).avAudioNode }
        ),

        .formant: Entry(
            title: "Formante",
            summary: "Resonancias tipo vocal robótica",
            icon: "character",
            tint: Color(red: 0.90, green: 0.80, blue: 0.40),
            unitName: "AudioKit · FormantFilter",
            parameters: [
                akSpec("centerFrequency", "Centro", 80...8000, 800, akHz),
                akSpec("attackDuration", "Ataque", 0...0.1, 0.007, akSecs),
                akSpec("decayDuration", "Caída", 0...0.1, 0.04, akSecs)
            ],
            summarize: { values in
                "centro \(akHz(values["centerFrequency"] ?? 800))"
            },
            make: { FormantFilter(Mixer()).avAudioNode },
            outputTrim: 0.3
        ),

        .moog: Entry(
            title: "Filtro Moog",
            summary: "Ladder cálido, de suave a autooscilante",
            icon: "circle.lefthalf.filled",
            tint: Color(red: 0.60, green: 0.90, blue: 0.50),
            unitName: "AudioKit · MoogLadder",
            parameters: [
                akSpec("cutoffFrequency", "Corte", 60...12000, 1200, akHz),
                akSpec("resonance", "Resonancia", 0...2, 0.8, akPlain)
            ],
            summarize: { values in
                "corte \(akHz(values["cutoffFrequency"] ?? 1200)) · res. \(akPlain(values["resonance"] ?? 0.8))"
            },
            make: { MoogLadder(Mixer()).avAudioNode }
        ),

        .saturation: Entry(
            title: "Saturación",
            summary: "Distorsión tanh suave o brutal",
            icon: "bolt.circle.fill",
            tint: Color(red: 1.00, green: 0.45, blue: 0.45),
            unitName: "AudioKit · TanhDistortion",
            parameters: [
                akSpec("pregain", "Pre-ganancia", 0...10, 4, akPlain),
                akSpec("postgain", "Post-ganancia", 0...10, 0.5, akPlain),
                akSpec("positiveShapeParameter", "Forma +", -10...10, 0, akPlain),
                akSpec("negativeShapeParameter", "Forma −", -10...10, 0, akPlain),
                akSpec("dryWetMix", "Mezcla", 0...1, 1.0, akPct)
            ],
            summarize: { values in
                "pre \(akPlain(values["pregain"] ?? 4)) · post \(akPlain(values["postgain"] ?? 0.5))"
            },
            make: { TanhDistortion(Mixer()).avAudioNode }
        ),

        .granularPitch: Entry(
            title: "Pitch granular",
            summary: "Pitch por ventanas: robot, coro o cristal",
            icon: "arrow.left.arrow.right",
            tint: Color(red: 0.50, green: 0.65, blue: 1.00),
            unitName: "AudioKit · PitchShifter",
            parameters: [
                akSpec("shift", "Semitonos", -24...24, 7, akSemis),
                akSpec("windowSize", "Ventana", 128...4096, 1024, akInt),
                akSpec("crossfade", "Crossfade", 32...2048, 512, akInt),
                akSpec("dryWetMix", "Mezcla", 0...1, 1.0, akPct)
            ],
            summarize: { values in
                "\(akSemis(values["shift"] ?? 7)) · ventana \(akInt(values["windowSize"] ?? 1024))"
            },
            make: { PitchShifter(Mixer()).avAudioNode }
        ),

        .zitaReverb: Entry(
            title: "Reverb Zita",
            summary: "Reverb estéreo de estudio",
            icon: "sparkles",
            tint: Color(red: 0.75, green: 0.55, blue: 1.00),
            unitName: "AudioKit · ZitaReverb",
            parameters: [
                akSpec("predelay", "Pre-delay", 10...100, 40, akSecs),
                akSpec("lowReleaseTime", "Cola graves", 1...8, 3, akSecs),
                akSpec("midReleaseTime", "Cola medios", 1...8, 2, akSecs),
                akSpec("dampingFrequency", "Damping", 1500...12000, 6000, akHz),
                akSpec("dryWetMix", "Mezcla", 0...1, 0.5, akPct)
            ],
            summarize: { values in
                "cola \(akSecs(values["midReleaseTime"] ?? 2)) · mezcla \(akPct(values["dryWetMix"] ?? 0.5))"
            },
            make: { ZitaReverb(Mixer()).avAudioNode }
        ),

        .resonator: Entry(
            title: "Resonador",
            summary: "Cuerda metálica que resuena con tu voz",
            icon: "guitars",
            tint: Color(red: 0.95, green: 0.65, blue: 0.90),
            unitName: "AudioKit · StringResonator",
            parameters: [
                akSpec("fundamentalFrequency", "Frecuencia base", 40...2000, 220, akHz),
                akSpec("feedback", "Resonancia", 0...1, 0.75, akPct)
            ],
            summarize: { values in
                "base \(akHz(values["fundamentalFrequency"] ?? 220))"
            },
            make: { StringResonator(Mixer()).avAudioNode },
            outputTrim: 0.3
        ),

        .variableDelay: Entry(
            title: "Delay variable",
            summary: "Eco con tiempo y realimentación libres",
            icon: "clock.arrow.circlepath",
            tint: Color(red: 1.00, green: 0.65, blue: 0.50),
            unitName: "AudioKit · VariableDelay",
            parameters: [
                akSpec("time", "Tiempo", 0.01...2, 0.3, akSecs),
                akSpec("feedback", "Realimentación", 0...1, 0.35, akPct),
                akSpec("dryWetMix", "Mezcla", 0...1, 0.5, akPct)
            ],
            summarize: { values in
                "\(akSecs(values["time"] ?? 0.3)) · realim. \(akPct(values["feedback"] ?? 0.35))"
            },
            make: { VariableDelay(Mixer()).avAudioNode }
        ),
        .autoPanner: Entry(
            title: "Auto-pan",
            summary: "La voz salta de izquierda a derecha",
            icon: "arrow.triangle.2.circlepath",
            tint: Color(red: 0.55, green: 0.85, blue: 0.95),
            unitName: "AudioKit · AutoPanner",
            parameters: [
                akSpec("frequency", "Velocidad", 0.1...20, 2, akHz),
                akSpec("depth", "Profundidad", 0...1, 0.8, akPct)
            ],
            summarize: { values in
                "\(akHz(values["frequency"] ?? 2)) · \(akPct(values["depth"] ?? 0.8))"
            },
            make: { AutoPanner(Mixer()).avAudioNode }
        ),

        .diodeLadder: Entry(
            title: "Filtro diodo",
            summary: "Ladder de diodos: ácido y agresivo",
            icon: "circle.hexagongrid.fill",
            tint: Color(red: 0.70, green: 0.85, blue: 0.55),
            unitName: "AudioKit · DiodeLadderFilter",
            parameters: [
                akSpec("cutoffFrequency", "Corte", 60...12000, 1500, akHz),
                akSpec("resonance", "Resonancia", 0...1, 0.5, akPlain)
            ],
            summarize: { values in
                "corte \(akHz(values["cutoffFrequency"] ?? 1500))"
            },
            make: { DiodeLadderFilter(Mixer()).avAudioNode }
        ),

        .korgFilter: Entry(
            title: "Filtro Korg",
            summary: "Paso bajo con saturación integrada",
            icon: "rectangle.grid.1x2.fill",
            tint: Color(red: 0.60, green: 0.80, blue: 0.95),
            unitName: "AudioKit · KorgLowPassFilter",
            parameters: [
                akSpec("cutoffFrequency", "Corte", 60...12000, 1200, akHz),
                akSpec("resonance", "Resonancia", 0...2, 1.0, akPlain),
                akSpec("saturation", "Saturación", 0...10, 0, akPlain)
            ],
            summarize: { values in
                "corte \(akHz(values["cutoffFrequency"] ?? 1200)) · sat. \(akPlain(values["saturation"] ?? 0))"
            },
            make: { KorgLowPassFilter(Mixer()).avAudioNode }
        ),

        .tb303: Entry(
            title: "Filtro TB-303",
            summary: "Acid: resonancia y distorsión de caja",
            icon: "bolt.horizontal.fill",
            tint: Color(red: 1.00, green: 0.80, blue: 0.35),
            unitName: "AudioKit · RolandTB303Filter",
            parameters: [
                akSpec("cutoffFrequency", "Corte", 60...8000, 500, akHz),
                akSpec("resonance", "Resonancia", 0...2, 0.6, akPlain),
                akSpec("distortion", "Distorsión", 0...4, 2, akPlain),
                akSpec("resonanceAsymmetry", "Asimetría", 0...1, 0.5, akPct)
            ],
            summarize: { values in
                "corte \(akHz(values["cutoffFrequency"] ?? 500)) · res. \(akPlain(values["resonance"] ?? 0.6))"
            },
            make: { RolandTB303Filter(Mixer()).avAudioNode }
        ),

        .modalResonance: Entry(
            title: "Resonancia modal",
            summary: "Campanas y tubos resonando con la voz",
            icon: "circle.circle.fill",
            tint: Color(red: 0.85, green: 0.75, blue: 0.95),
            unitName: "AudioKit · ModalResonanceFilter",
            parameters: [
                akSpec("frequency", "Frecuencia", 60...5000, 500, akHz),
                akSpec("qualityFactor", "Q", 0...100, 12, akPlain)
            ],
            summarize: { values in
                "\(akHz(values["frequency"] ?? 500)) · Q \(akPlain(values["qualityFactor"] ?? 12))"
            },
            make: { ModalResonanceFilter(Mixer()).avAudioNode },
            outputTrim: 0.15
        ),

        .costelloReverb: Entry(
            title: "Reverb Costello",
            summary: "Reverb brillante con balance y damping",
            icon: "moon.stars.fill",
            tint: Color(red: 0.65, green: 0.55, blue: 1.00),
            unitName: "AudioKit · CostelloReverb",
            parameters: [
                akSpec("feedback", "Cola", 0...1, 0.6, akPct),
                akSpec("cutoffFrequency", "Brillo", 500...12000, 4000, akHz),
                akSpec("balance", "Mezcla", 0...1, 0.8, akPct)
            ],
            summarize: { values in
                "cola \(akPct(values["feedback"] ?? 0.6)) · mezcla \(akPct(values["balance"] ?? 0.8))"
            },
            make: { CostelloReverb(Mixer()).avAudioNode }
        ),

        .clipper: Entry(
            title: "Clipper",
            summary: "Recorte duro para voces rotas y 8-bit",
            icon: "scissors",
            tint: Color(red: 1.00, green: 0.55, blue: 0.55),
            unitName: "AudioKit · Clipper",
            parameters: [
                akSpec("limit", "Límite", 0.05...1, 0.4, akPlain)
            ],
            summarize: { values in
                "límite \(akPlain(values["limit"] ?? 0.4))"
            },
            make: { Clipper(Mixer()).avAudioNode }
        ),

        .autotune: Entry(
            title: "Autotune",
            summary: "Afinación forzada estilo T-Pain",
            icon: "tuningfork",
            tint: Color(red: 0.40, green: 0.95, blue: 0.70),
            unitName: "AudioKit · PitchCorrect",
            parameters: [
                akSpec("speed", "Velocidad de corrección", 0...1, 0.5, akPct),
                akSpec("amount", "Cantidad", 0...1, 1.0, akPct)
            ],
            summarize: { values in
                "corrección \(akPct(values["amount"] ?? 1)) · vel. \(akPct(values["speed"] ?? 0.5))"
            },
            make: { PitchCorrect(Mixer()).avAudioNode }
        )
    ]
}
