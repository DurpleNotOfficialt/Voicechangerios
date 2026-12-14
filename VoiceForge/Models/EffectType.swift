import SwiftUI

/// Tipos de capa disponibles. Los primeros se implementan con Audio Units nativos de
/// Apple (`AVAudioUnitTimePitch`, `AVAudioUnitVarispeed`, `AVAudioUnitReverb`,
/// `AVAudioUnitDelay`, `AVAudioUnitDistortion`, `AVAudioUnitEQ`, `DynamicsProcessor`
/// y `PeakLimiter`); el resto usa el DSP de AudioKit / Soundpipe (SPM).
enum EffectType: String, CaseIterable, Codable, Identifiable {
    case pitch
    case speed
    case reverb
    case reverbVintage
    case delay
    case distortion
    case equalizer
    case filter
    case compressor
    case limiter

    // AudioKit / Soundpipe
    case chorus
    case phaser
    case tremolo
    case vibrato
    case autoWah
    case bitcrusher
    case formant
    case moog
    case saturation
    case granularPitch
    case zitaReverb
    case resonator
    case variableDelay
    case autoPanner
    case diodeLadder
    case korgFilter
    case tb303
    case modalResonance
    case costelloReverb
    case clipper
    case autotune

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pitch: return "MultiPitch"
        case .speed: return "Velocidad"
        case .reverb: return "Reverb"
        case .reverbVintage: return "Reverb vintage"
        case .delay: return "Delay"
        case .distortion: return "Distorsión"
        case .equalizer: return "Ecualizador"
        case .filter: return "Filtro"
        case .compressor: return "Compresor"
        case .limiter: return "Limitador"
        default: return AudioKitCatalog.entry(for: self)?.title ?? rawValue
        }
    }

    var summary: String {
        switch self {
        case .pitch: return "Varias voces afinadas a la vez: 12, −12, 9, 4…"
        case .speed: return "Cinta lenta, chipmunk o acelerado"
        case .reverb: return "Salas, halls, plates y catedrales"
        case .reverbVintage: return "Reverb algorítmica de cola larga"
        case .delay: return "Ecos, slapback y repeticiones"
        case .distortion: return "Radio, alien, robot y roturas"
        case .equalizer: return "Graves, medios y agudos"
        case .filter: return "Paso bajo, alto, banda y resonancias"
        case .compressor: return "Nivela la voz y controla los picos"
        case .limiter: return "Evita saturación al final de la cadena"
        default: return AudioKitCatalog.entry(for: self)?.summary ?? ""
        }
    }

    var icon: String {
        switch self {
        case .pitch: return "arrow.up.arrow.down"
        case .speed: return "speedometer"
        case .reverb: return "waveform"
        case .reverbVintage: return "waveform.path"
        case .delay: return "arrow.2.squarepath"
        case .distortion: return "bolt.fill"
        case .equalizer: return "slider.horizontal.3"
        case .filter: return "line.3.horizontal.decrease"
        case .compressor: return "arrow.down.right.and.arrow.up.left"
        case .limiter: return "arrow.up.to.line"
        default: return AudioKitCatalog.entry(for: self)?.icon ?? "waveform"
        }
    }

    var tint: Color {
        switch self {
        case .pitch: return Color(red: 0.42, green: 0.72, blue: 1.00)
        case .speed: return Color(red: 0.34, green: 0.92, blue: 0.78)
        case .reverb: return Color(red: 0.68, green: 0.50, blue: 1.00)
        case .reverbVintage: return Color(red: 0.95, green: 0.50, blue: 0.85)
        case .delay: return Color(red: 1.00, green: 0.60, blue: 0.42)
        case .distortion: return Color(red: 1.00, green: 0.40, blue: 0.52)
        case .equalizer: return Color(red: 0.95, green: 0.85, blue: 0.35)
        case .filter: return Color(red: 0.30, green: 0.85, blue: 0.92)
        case .compressor: return Color(red: 0.45, green: 0.90, blue: 0.55)
        case .limiter: return Color(red: 1.00, green: 0.75, blue: 0.35)
        default: return AudioKitCatalog.entry(for: self)?.tint ?? AppTheme.accent
        }
    }

    /// Unidad nativa que implementa la capa (se muestra en el editor).
    var nativeUnitName: String {
        switch self {
        case .pitch: return "AVAudioUnitTimePitch × voces"
        case .speed: return "AVAudioUnitVarispeed"
        case .reverb: return "AVAudioUnitReverb"
        case .reverbVintage: return "Reverb2"
        case .delay: return "AVAudioUnitDelay"
        case .distortion: return "AVAudioUnitDistortion"
        case .equalizer: return "AVAudioUnitEQ · 3 bandas"
        case .filter: return "AVAudioUnitEQ · 1 banda"
        case .compressor: return "DynamicsProcessor"
        case .limiter: return "PeakLimiter"
        default: return AudioKitCatalog.entry(for: self)?.unitName ?? "AudioKit"
        }
    }

    /// `true` si la unidad está presente en el sistema.
    var isAvailable: Bool {
        switch self {
        case .compressor: return NativeEffectAvailability.dynamicsProcessor
        case .reverbVintage: return NativeEffectAvailability.reverb2
        case .limiter: return NativeEffectAvailability.peakLimiter
        case .pitch, .speed, .reverb, .delay, .distortion, .equalizer, .filter: return true
        default: return AudioKitCatalog.entry(for: self) != nil
        }
    }

    /// Casos que se pueden ofrecer en la interfaz en este dispositivo.
    static var availableCases: [EffectType] {
        allCases.filter { $0.isAvailable }
    }
}
