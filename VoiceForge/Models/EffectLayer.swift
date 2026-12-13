import Foundation

/// Una capa de la cadena. Cada capa corresponde a un Audio Unit nativo.
/// Todos los parámetros se guardan en un único struct para que la persistencia
/// y la duplicación de capas sean triviales.
struct EffectLayer: Identifiable, Codable, Hashable {
    var id: UUID
    var type: EffectType
    var isEnabled: Bool
    var name: String

    // Parámetros compartidos
    var wetDry: Double

    // Pitch (AVAudioUnitTimePitch)
    var pitchCents: Double
    var overlap: Double

    // Velocidad (AVAudioUnitVarispeed)
    var rate: Double

    // Reverb (AVAudioUnitReverb)
    var reverbPreset: Int

    // Delay (AVAudioUnitDelay)
    var delayTime: Double
    var feedback: Double
    var cutoff: Double

    // Distorsión (AVAudioUnitDistortion)
    var distortionPreset: Int
    var preGain: Double

    // Ecualizador (AVAudioUnitEQ de 3 bandas)
    var lowGain: Double
    var midGain: Double
    var highGain: Double

    init(id: UUID = UUID(), type: EffectType) {
        self.id = id
        self.type = type
        self.isEnabled = true
        self.name = type.title

        self.wetDry = 50
        self.pitchCents = 0
        self.overlap = 8
        self.rate = 1
        self.reverbPreset = 3
        self.delayTime = 0.3
        self.feedback = 30
        self.cutoff = 12000
        self.distortionPreset = 20
        self.preGain = -6
        self.lowGain = 0
        self.midGain = 0
        self.highGain = 0

        switch type {
        case .pitch:
            pitchCents = 0
        case .speed:
            rate = 1
        case .reverb:
            wetDry = 35
            reverbPreset = 3
        case .delay:
            wetDry = 30
            delayTime = 0.30
            feedback = 30
        case .distortion:
            wetDry = 40
            distortionPreset = 20
            preGain = -6
        case .equalizer:
            lowGain = 0
            midGain = 0
            highGain = 0
        }
    }

    /// Texto corto que resume la capa en la lista.
    var summary: String {
        switch type {
        case .pitch:
            let cents = Int(pitchCents.rounded())
            if cents == 0 { return "Sin cambio de tono" }
            return cents > 0 ? "Agudo +\(cents) cents" : "Grave \(cents) cents"
        case .speed:
            return String(format: "Velocidad x%.2f", rate)
        case .reverb:
            let preset = PresetNames.reverb[safe: reverbPreset] ?? "Reverb"
            return "\(preset) · \(Int(wetDry.rounded()))% mezcla"
        case .delay:
            return String(format: "%.2f s · eco %d%%", delayTime, Int(feedback.rounded()))
        case .distortion:
            let preset = PresetNames.distortion[safe: distortionPreset] ?? "Distorsión"
            return "\(preset) · \(Int(wetDry.rounded()))%"
        case .equalizer:
            return String(
                format: "Bajos %+.0f · Medios %+.0f · Agudos %+.0f dB",
                lowGain, midGain, highGain
            )
        }
    }
}
