import SwiftUI

/// Tipos de capa disponibles. Todos se implementan con Audio Units nativos de Apple:
/// `AVAudioUnitTimePitch`, `AVAudioUnitVarispeed`, `AVAudioUnitReverb`,
/// `AVAudioUnitDelay`, `AVAudioUnitDistortion` y `AVAudioUnitEQ`.
enum EffectType: String, CaseIterable, Codable, Identifiable {
    case pitch
    case speed
    case reverb
    case delay
    case distortion
    case equalizer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pitch: return "Pitch"
        case .speed: return "Velocidad"
        case .reverb: return "Reverb"
        case .delay: return "Delay"
        case .distortion: return "Distorsión"
        case .equalizer: return "Ecualizador"
        }
    }

    var summary: String {
        switch self {
        case .pitch: return "Sube o baja el tono sin cambiar la duración"
        case .speed: return "Cinta lenta, chipmunk o acelerado"
        case .reverb: return "Salas, halls, plates y catedrales"
        case .delay: return "Ecos, slapback y repeticiones"
        case .distortion: return "Radio, alien, robot y roturas"
        case .equalizer: return "Graves, medios y agudos"
        }
    }

    var icon: String {
        switch self {
        case .pitch: return "arrow.up.arrow.down"
        case .speed: return "speedometer"
        case .reverb: return "waveform"
        case .delay: return "arrow.2.squarepath"
        case .distortion: return "bolt.fill"
        case .equalizer: return "slider.horizontal.3"
        }
    }

    var tint: Color {
        switch self {
        case .pitch: return Color(red: 0.42, green: 0.72, blue: 1.00)
        case .speed: return Color(red: 0.34, green: 0.92, blue: 0.78)
        case .reverb: return Color(red: 0.68, green: 0.50, blue: 1.00)
        case .delay: return Color(red: 1.00, green: 0.60, blue: 0.42)
        case .distortion: return Color(red: 1.00, green: 0.40, blue: 0.52)
        case .equalizer: return Color(red: 0.95, green: 0.85, blue: 0.35)
        }
    }
}
