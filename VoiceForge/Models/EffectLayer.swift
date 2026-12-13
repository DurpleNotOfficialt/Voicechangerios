import Foundation

/// Una capa de la cadena. Cada capa corresponde a un Audio Unit nativo.
/// Todos los parámetros se guardan en un único struct para que la persistencia
/// y la duplicación de capas sean triviales.
struct EffectLayer: Identifiable, Codable, Hashable {
    var id: UUID
    var type: EffectType
    var isEnabled: Bool
    var name: String

    // Mezcla húmeda compartida (reverb / delay / distorsión)
    var wetDry: Double

    // Pitch (AVAudioUnitTimePitch)
    var pitchCents: Double
    var overlap: Double

    // Velocidad (AVAudioUnitVarispeed)
    var rate: Double

    // Reverb (AVAudioUnitReverb)
    var reverbPreset: Int

    // Reverb vintage (Reverb2)
    var reverbDecay: Double
    var reverbDamping: Double
    var reverbRandomize: Double

    // Delay (AVAudioUnitDelay) y filtro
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

    // Filtro (AVAudioUnitEQ de 1 banda)
    var filterMode: Int
    var resonance: Double

    // Compresor (DynamicsProcessor)
    var threshold: Double
    var headroom: Double
    var attackTime: Double
    var releaseTime: Double
    var makeupGain: Double

    // Limitador (PeakLimiter)
    var limiterPreGain: Double
    var limiterAttack: Double
    var limiterDecay: Double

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
        self.reverbDecay = 2.0
        self.reverbDamping = 1.0
        self.reverbRandomize = 50
        self.delayTime = 0.3
        self.feedback = 30
        self.cutoff = 12000
        self.distortionPreset = 20
        self.preGain = -6
        self.lowGain = 0
        self.midGain = 0
        self.highGain = 0
        self.filterMode = 0
        self.resonance = 1.0
        self.threshold = -18
        self.headroom = 5
        self.attackTime = 0.005
        self.releaseTime = 0.1
        self.makeupGain = 3
        self.limiterPreGain = 0
        self.limiterAttack = 0.012
        self.limiterDecay = 0.024

        switch type {
        case .pitch:
            pitchCents = 0
        case .speed:
            rate = 1
        case .reverb:
            wetDry = 35
            reverbPreset = 3
        case .reverbVintage:
            wetDry = 35
            reverbDecay = 2.0
            reverbDamping = 1.0
            reverbRandomize = 50
            makeupGain = 0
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
        case .filter:
            filterMode = 0
            cutoff = 900
            resonance = 1.0
        case .compressor:
            threshold = -18
            headroom = 5
            attackTime = 0.005
            releaseTime = 0.12
            makeupGain = 3
        case .limiter:
            limiterPreGain = 0
            limiterAttack = 0.012
            limiterDecay = 0.024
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
        case .reverbVintage:
            return String(format: "Cola %.1f s · %d%% mezcla", reverbDecay, Int(wetDry.rounded()))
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
        case .filter:
            let mode = PresetNames.filters[safe: filterMode] ?? "Filtro"
            return mode + String(format: " · %.0f Hz", cutoff)
        case .compressor:
            return String(
                format: "Umbral %.0f dB · ataque %.0f ms · %+.0f dB",
                threshold, attackTime * 1000, makeupGain
            )
        case .limiter:
            return String(format: "Pre-ganancia %+.0f dB · techo 0 dB", limiterPreGain)
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, type, isEnabled, name, wetDry
        case pitchCents, overlap, rate, reverbPreset
        case reverbDecay, reverbDamping, reverbRandomize
        case delayTime, feedback, cutoff
        case distortionPreset, preGain
        case lowGain, midGain, highGain
        case filterMode, resonance
        case threshold, headroom, attackTime, releaseTime, makeupGain
        case limiterPreGain, limiterAttack, limiterDecay
    }
}

// MARK: - Decodificación tolerante

extension EffectLayer {
    /// Decodifica cada campo con un valor por defecto para que las cadenas
    /// guardadas con versiones anteriores de la app sigan funcionando al
    /// añadirse capas y parámetros nuevos.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedType = try container.decodeIfPresent(EffectType.self, forKey: .type) ?? .pitch
        self.init(type: decodedType)

        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? id
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? isEnabled
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? name
        wetDry = try container.decodeIfPresent(Double.self, forKey: .wetDry) ?? wetDry
        pitchCents = try container.decodeIfPresent(Double.self, forKey: .pitchCents) ?? pitchCents
        overlap = try container.decodeIfPresent(Double.self, forKey: .overlap) ?? overlap
        rate = try container.decodeIfPresent(Double.self, forKey: .rate) ?? rate
        reverbPreset = try container.decodeIfPresent(Int.self, forKey: .reverbPreset) ?? reverbPreset
        reverbDecay = try container.decodeIfPresent(Double.self, forKey: .reverbDecay) ?? reverbDecay
        reverbDamping = try container.decodeIfPresent(Double.self, forKey: .reverbDamping) ?? reverbDamping
        reverbRandomize = try container.decodeIfPresent(Double.self, forKey: .reverbRandomize) ?? reverbRandomize
        delayTime = try container.decodeIfPresent(Double.self, forKey: .delayTime) ?? delayTime
        feedback = try container.decodeIfPresent(Double.self, forKey: .feedback) ?? feedback
        cutoff = try container.decodeIfPresent(Double.self, forKey: .cutoff) ?? cutoff
        distortionPreset = try container.decodeIfPresent(Int.self, forKey: .distortionPreset) ?? distortionPreset
        preGain = try container.decodeIfPresent(Double.self, forKey: .preGain) ?? preGain
        lowGain = try container.decodeIfPresent(Double.self, forKey: .lowGain) ?? lowGain
        midGain = try container.decodeIfPresent(Double.self, forKey: .midGain) ?? midGain
        highGain = try container.decodeIfPresent(Double.self, forKey: .highGain) ?? highGain
        filterMode = try container.decodeIfPresent(Int.self, forKey: .filterMode) ?? filterMode
        resonance = try container.decodeIfPresent(Double.self, forKey: .resonance) ?? resonance
        threshold = try container.decodeIfPresent(Double.self, forKey: .threshold) ?? threshold
        headroom = try container.decodeIfPresent(Double.self, forKey: .headroom) ?? headroom
        attackTime = try container.decodeIfPresent(Double.self, forKey: .attackTime) ?? attackTime
        releaseTime = try container.decodeIfPresent(Double.self, forKey: .releaseTime) ?? releaseTime
        makeupGain = try container.decodeIfPresent(Double.self, forKey: .makeupGain) ?? makeupGain
        limiterPreGain = try container.decodeIfPresent(Double.self, forKey: .limiterPreGain) ?? limiterPreGain
        limiterAttack = try container.decodeIfPresent(Double.self, forKey: .limiterAttack) ?? limiterAttack
        limiterDecay = try container.decodeIfPresent(Double.self, forKey: .limiterDecay) ?? limiterDecay
    }
}
