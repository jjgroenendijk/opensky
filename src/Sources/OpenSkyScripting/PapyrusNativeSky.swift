// The sun and sky natives: `Game.GetSunPositionX`, `Y`, and `Z`, `Weather.GetSkyMode`,
// `Game.IsPlayerSungazing`, and `Game.SetSunGazeImageSpaceModifier`, whose modifier plays
// after half a second of looking at the sun. See
// docs/skyrim/scripting/papyrus-session-natives.md#the-sun.

import Foundation
import OpenSkyFormatsESM
public import OpenSkyScriptingInterface
import simd

extension PapyrusNativeFunctions.SkyNatives {
    static func installSky(into registry: inout PapyrusNativeRegistry) {
        for (axis, name) in ["GetSunPositionX", "GetSunPositionY", "GetSunPositionZ"].enumerated() {
            scriptState("Game", name, into: &registry) { _, bridge, _ in
                // "The X position of the sun, or 0.0 if the sun is not up."
                guard let position = bridge.sunGaze.sunPosition()
                else { return .returned(.float(0)) }
                return .returned(.float(position[axis]))
            }
        }
        // A global function, so it has no receiver.
        registry.register(PapyrusNativeFunction(
            scriptName: "Weather", functionName: "GetSkyMode"
        ) { call, context in
            guard
                let mode = (context.world as? PapyrusWorldStateBridge)?.natives.session.skyMode
            else { return failure(call, "GetSkyMode needs the sky") }
            return .returned(.integer(mode()))
        })
        // "Checks to the see if the player is looking directly at the sun."
        scriptState("Game", "IsPlayerSungazing", into: &registry) { _, bridge, _ in
            .returned(.boolean(bridge.isPlayerSunGazing))
        }
        scriptState("Game", "SetSunGazeImageSpaceModifier", into: &registry) { call, bridge, _ in
            bridge.runState.sunGazeModifier = objectArgument(call, at: 0)
                .flatMap(bridge.referenceKey(for:))
            return .returned(.none)
        }
    }
}

/// The game's sun-gaze test (docs/skyrim/scripting/papyrus-session-natives.md#the-sun).
nonisolated public enum PapyrusSunGaze: Sendable {
    /// cos 10 degrees: the facing must be within 10 degrees of the sun.
    public static let minimumCosine: Float = 0.98480803
    /// Seconds of gazing without a break before the modifier applies.
    public static let modifierDelay: Float = 0.5

    public static func isGazing(_ sky: PapyrusSunGazeSky) -> Bool {
        sky.isFullSky && sky.isSunHours && sky.sunVisibility >= 1
            && isGazing(forward: sky.facing, towardSun: sky.towardSun)
    }

    static func isGazing(forward: SIMD3<Float>, towardSun: SIMD3<Float>) -> Bool {
        let lengths = simd_length(forward) * simd_length(towardSun)
        guard lengths > 0, lengths.isFinite else { return false }
        return simd_dot(forward, towardSun) / lengths > minimumCosine
    }
}

/// The gaze flag and the time it has held, stepped once a player update.
nonisolated public struct SunGazeTimer: Equatable, Sendable {
    public private(set) var isGazing = false
    public private(set) var seconds: Float = 0
    public private(set) var hasApplied = false

    public init() {}

    /// Returns true on the one update the modifier applies. A failed test clears it all.
    public mutating func advance(gazing: Bool, seconds step: Float) -> Bool {
        guard gazing else {
            self = SunGazeTimer()
            return false
        }
        if isGazing {
            seconds += max(step, 0)
        } else {
            isGazing = true
        }
        guard !hasApplied, seconds >= PapyrusSunGaze.modifierDelay else { return false }
        hasApplied = true
        return true
    }
}

extension PapyrusWorldStateBridge.SunGaze {
    /// The point `PapyrusWorldStateBridge.sunDistance` from the player's eye toward the sun, or nil
    /// while it is down.
    func sunPosition() -> SIMD3<Float>? {
        guard
            let toward = bridge.natives.session.towardSun?(),
            let view = bridge.natives.session.playerView?()
        else { return nil }
        return view.eye + simd_normalize(toward) * PapyrusWorldStateBridge.sunDistance
    }

    /// The flag as the last player update left it.
    public var isPlayerSunGazing: Bool {
        bridge.runState.sunGaze.isGazing
    }

    /// Once a player update: steps the flag, and applies the scripted modifier once after
    /// `PapyrusSunGaze.modifierDelay` of gazing
    /// (<https://ck.uesp.net/wiki/SetSunGazeImageSpaceModifier_-_Game>).
    public func updateSunGaze(seconds: Float) {
        let gazing = bridge.natives.session.sunGazeSky?().map(PapyrusSunGaze.isGazing) ?? false
        guard
            bridge.runState.sunGaze.advance(gazing: gazing, seconds: seconds),
            let modifier = bridge.runState.sunGazeModifier else { return }
        _ = bridge.ports.effectPresenter?.applyImageSpaceModifier(
            modifier, strength: 1, held: false, fadeSeconds: 0
        )
    }
}
