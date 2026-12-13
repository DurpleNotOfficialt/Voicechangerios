import Foundation
import AVFoundation
import AudioToolbox

/// Comprueba qué Audio Units de efecto de Apple están disponibles en este
/// dispositivo. Algunas unidades (DynamicsProcessor, PeakLimiter) existen en iOS
/// pero conviene no darlas por hechas: si no estuvieran, la app las oculta en
/// lugar de intentar instanciarlas y provocar una excepción del motor.
enum NativeEffectAvailability {
    static let dynamicsProcessor: Bool = isSupported(
        componentType: UInt32(kAudioUnitType_Effect),
        componentSubType: UInt32(kAudioUnitSubType_DynamicsProcessor)
    )

    static let peakLimiter: Bool = isSupported(
        componentType: UInt32(kAudioUnitType_Effect),
        componentSubType: UInt32(kAudioUnitSubType_PeakLimiter)
    )

    static let reverb2: Bool = isSupported(
        componentType: UInt32(kAudioUnitType_Effect),
        componentSubType: UInt32(kAudioUnitSubType_Reverb2)
    )

    private static func isSupported(componentType: OSType, componentSubType: OSType) -> Bool {
        let description = AudioComponentDescription(
            componentType: componentType,
            componentSubType: componentSubType,
            componentManufacturer: UInt32(kAudioUnitManufacturer_Apple),
            componentFlags: 0,
            componentFlagsMask: 0
        )
        return !AVAudioUnitComponentManager.shared().components(matching: description).isEmpty
    }
}
