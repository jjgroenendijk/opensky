import Foundation
public import OpenSkyGameData

nonisolated public struct MountSettings: Equatable, Sendable {
    /// The fastest a ridden mount without a movement type turns. OpenSky's value: the
    /// game reads the turn rate from the movement type.
    var turnDegreesPerSecond: Float = 45
    /// `fMountedMaxLookingDown`: how far, in degrees, a horse rider may look down.
    public var maximumLookDownDegrees: Float = 40
    /// `fFlyingMountedMaxLookingDown`: how far, in degrees, a dragon rider may look down.
    public var flyingMaximumLookDownDegrees: Float = 70
    /// `fHorseMaxUpwardPitch` and `fDragonMaxUpwardPitch`: how far, in degrees, the rider's
    /// view may pitch up (docs/skyrim/animation/head-tracking.md).
    public var horseMaximumUpwardPitchDegrees: Float = 25
    public var dragonMaximumUpwardPitchDegrees: Float = 45
    /// `fSittingMaxLookingDown`: how far, in degrees, a seated player may look down
    /// (docs/skyrim/animation/actor-graphs.md#pose).
    public var sittingMaximumLookDownDegrees: Float = 40
    /// `sNotAllowedToUseAutoDoorsWhileonHorse`: why a rider cannot use a door.
    public var doorRefusal = "Dismount Horse before going through door."
    /// `sRide`: the use-key prompt on a mount.
    public var ride = "Ride"
    /// `sSteal`: the prompt on a mount whose ride is a theft.
    public var steal = "Steal"
    /// `sYes` and `sNo`: the buttons of the steal question.
    public var yes = "Yes"
    public var no = "No"
    /// `sTESVDLC2FlyingMountLandingMessage`: the rider ordered a ridden dragon to land.
    /// The vanilla text is localised; this default is OpenSky's.
    public var landingMessage = "Landing."
    /// `sTESVDLC2FlyingMountCancelLandingMessage`: the rider called the landing off.
    public var cancelLandingMessage = "Landing cancelled."
    /// `sTESVDLC2FlyingMountCannotLandMessage`: a script refuses landing requests here.
    public var cannotLandMessage = "You cannot land here."
    /// The lock button found no actor in range. No setting with this text was found.
    public var noLockTargetMessage = "No target in range."

    public static let vanilla = Self()

    public init() {}

    public var turnRate: Float {
        turnDegreesPerSecond * .pi / 180
    }

    /// The pitch a rider's view may take on `kind`, in radians; negative looks down. A horse
    /// rider is held down only while the weapon is drawn or being put away; a dragon rider
    /// always (docs/skyrim/world/riding.md#steering).
    public func lookPitchRange(on kind: MountKind, weaponOut: Bool) -> ClosedRange<Float> {
        let (down, up) = switch kind {
        case .horse: (weaponOut ? maximumLookDownDegrees : 90, horseMaximumUpwardPitchDegrees)
        case .dragon: (flyingMaximumLookDownDegrees, dragonMaximumUpwardPitchDegrees)
        }
        return -down * .pi / 180 ... up * .pi / 180
    }

    public var sittingMaximumLookDown: Float {
        sittingMaximumLookDownDegrees * .pi / 180
    }

    public static func resolve(store: GameSettingStore) -> Self {
        resolve(store: store, text: { _ in nil })
    }

    public static func resolve(store: GameSettingStore, text: GameTextResolver) -> Self {
        var settings = vanilla
        let limits: [(String, WritableKeyPath<Self, Float>)] = [
            ("fMountedMaxLookingDown", \.maximumLookDownDegrees),
            ("fFlyingMountedMaxLookingDown", \.flyingMaximumLookDownDegrees),
            ("fHorseMaxUpwardPitch", \.horseMaximumUpwardPitchDegrees),
            ("fDragonMaxUpwardPitch", \.dragonMaximumUpwardPitchDegrees),
            ("fSittingMaxLookingDown", \.sittingMaximumLookDownDegrees)
        ]
        for (editorID, keyPath) in limits {
            if let degrees = store.number(editorID), degrees > 0 {
                settings[keyPath: keyPath] = degrees
            }
        }
        store.read(
            "sNotAllowedToUseAutoDoorsWhileonHorse", into: &settings, \.doorRefusal, text: text
        )
        store.read("sRide", into: &settings, \.ride, text: text)
        store.read("sSteal", into: &settings, \.steal, text: text)
        store.read("sYes", into: &settings, \.yes, text: text)
        store.read("sNo", into: &settings, \.no, text: text)
        store.read(
            "sTESVDLC2FlyingMountLandingMessage", into: &settings, \.landingMessage, text: text
        )
        store.read(
            "sTESVDLC2FlyingMountCancelLandingMessage", into: &settings,
            \.cancelLandingMessage, text: text
        )
        store.read(
            "sTESVDLC2FlyingMountCannotLandMessage", into: &settings,
            \.cannotLandMessage, text: text
        )
        return settings
    }
}
