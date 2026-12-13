import Foundation

/// Nombres legibles de los presets que exponen los Audio Units nativos.
/// El índice coincide exactamente con el `rawValue` del enum de AVFoundation.
enum PresetNames {
    static let reverb: [String] = [
        "Sala pequeña",
        "Sala mediana",
        "Sala grande",
        "Hall mediano",
        "Hall grande",
        "Plate",
        "Cámara mediana",
        "Cámara grande",
        "Catedral",
        "Sala grande II",
        "Hall mediano II",
        "Hall mediano III",
        "Hall grande II"
    ]

    static let filters: [String] = [
        "Paso bajo",
        "Paso alto",
        "Paso banda",
        "Resonante bajo",
        "Resonante alto"
    ]

    static let distortion: [String] = [
        "Drums Bit Brush",
        "Drums Buffer Beats",
        "Drums Lo-Fi",
        "Multi Broken Speaker",
        "Multi Cellphone Concert",
        "Multi Decimated 1",
        "Multi Decimated 2",
        "Multi Decimated 3",
        "Multi Decimated 4",
        "Multi Distorted Funk",
        "Multi Distorted Cubed",
        "Multi Distorted Squared",
        "Multi Echo 1",
        "Multi Echo 2",
        "Multi Echo Tight 1",
        "Multi Echo Tight 2",
        "Multi Everything Is Broken",
        "Speech Alien Chatter",
        "Speech Cosmic Interference",
        "Speech Golden Pi",
        "Speech Radio Tower",
        "Speech Waves"
    ]
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
