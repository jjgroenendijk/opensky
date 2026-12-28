// Engine state for vanilla `Interface\hudmenu.swf`. Converts typed values into
// the movie's observed AS2 functions on `/HUDMovieBaseInstance`. The caller
// batches calls through `Renderer.updateSWFRuntime`.

import Foundation
public import OpenSkyFormatsSWF
public import OpenSkyMenusInterface

nonisolated public struct HUDMeterValues: Equatable, Sendable {
    public var health: Float
    public var magicka: Float
    public var stamina: Float

    static let full = HUDMeterValues(health: 1, magicka: 1, stamina: 1)
}

nonisolated public enum HUDCompassMarkerKind: Equatable, Sendable {
    case location
    case quest
    case questDoor
    case enemy
    case undiscovered
    case playerSet

    public var movieProperty: String {
        switch self {
        case .location: "CompassMarkerLocations"
        case .quest: "CompassMarkerQuest"
        case .questDoor: "CompassMarkerQuestDoor"
        case .enemy: "CompassMarkerEnemy"
        case .undiscovered: "CompassMarkerUndiscovered"
        case .playerSet: "CompassMarkerPlayerSet"
        }
    }
}

nonisolated public struct HUDCompassMarker: Equatable, Sendable {
    public let headingDegrees: Float
    public let opacityPercent: Float
    public let kind: HUDCompassMarkerKind
    public let scalePercent: Float

    public init(
        headingDegrees: Float,
        opacityPercent: Float = 100,
        kind: HUDCompassMarkerKind,
        scalePercent: Float = 100
    ) {
        self.headingDegrees = headingDegrees
        self.opacityPercent = opacityPercent
        self.kind = kind
        self.scalePercent = scalePercent
    }
}

nonisolated public enum HUDMovieError: Error, Equatable {
    case movieLoaderUnavailable
    case missingDisplayObject(String)
    case missingEntryPoint(String)
}

nonisolated public enum HUDMovieBridge: Sendable {
    public static let moviePath = "interface\\hudmenu.swf"
    public static let targetPath = "/HUDMovieBaseInstance"
    static let requiredEntryPoints = [
        "SetCompassAngle",
        "SetCompassMarkers",
        "SetCrosshairEnabled",
        "SetCrosshairTarget",
        "SetHealthMeterPercent",
        "SetMagickaMeterPercent",
        "SetStaminaMeterPercent"
    ]
    private static let meterPaths: [(HUDModeClip, String)] = [
        (.health, "/HUDMovieBaseInstance/Health"),
        (.magicka, "/HUDMovieBaseInstance/Magica"),
        (.stamina, "/HUDMovieBaseInstance/Stamina")
    ]
    private static let enemyHealthPath = "/HUDMovieBaseInstance/EnemyHealth_mc"
    private static let enemyNamePath =
        "/HUDMovieBaseInstance/EnemyHealth_mc/BracketsInstance/RolloverNameInstance"
    private static let itemInfoPaths = [
        "/HUDMovieBaseInstance/RolloverInfoInstance",
        "/HUDMovieBaseInstance/GrayBarInstance"
    ]
    private static let subtitlePath = "/HUDMovieBaseInstance/SubtitleTextHolder"

    static func validate(runtime: SWFMovieRuntime) throws {
        guard let target = runtime.node(atPath: targetPath, from: runtime.root) else {
            throw HUDMovieError.missingDisplayObject(targetPath)
        }
        for name in requiredEntryPoints
            where target.object.lookup(name)?.property.value.functionValue == nil
        {
            throw HUDMovieError.missingEntryPoint(name)
        }
    }

    static func initialize(
        runtime: SWFMovieRuntime,
        meters: HUDMeterValues = .full,
        headingDegrees: Float = 0,
        markers: [HUDCompassMarker] = [],
        activationPrompt: String? = nil
    ) {
        // First, because it moves every part and sizes the prompt
        // (docs/skyrim/ui/hud.md#the-start-of-the-movie).
        runtime.callMovie("InitExtensions", atPath: targetPath)
        setCrosshairEnabled(true, runtime: runtime)
        setMeters(meters, force: true, runtime: runtime)
        setEnemyHealth(nil, runtime: runtime)
        setCompassMarkers(markers, runtime: runtime)
        setCompassHeading(headingDegrees, runtime: runtime)
        setActivationPrompt(activationPrompt, runtime: runtime)
        setAuthoredPlaceholderTextEnabled(false, runtime: runtime)
    }

    static func setCrosshairEnabled(_ enabled: Bool, runtime: SWFMovieRuntime) {
        call("SetCrosshairEnabled", [.boolean(enabled)], runtime: runtime)
    }

    /// A change that is not forced plays the meter's fade-in, which is how the
    /// game shows a bar that is below full. A forced value only moves the fill.
    public static func setMeters(
        _ meters: HUDMeterValues,
        force: Bool = false,
        runtime: SWFMovieRuntime
    ) {
        meter("SetHealthMeterPercent", value: meters.health, force: force, runtime: runtime)
        meter("SetMagickaMeterPercent", value: meters.magicka, force: force, runtime: runtime)
        meter("SetStaminaMeterPercent", value: meters.stamina, force: force, runtime: runtime)
    }

    /// The name and health bar under the compass for the actor the player is
    /// fighting. Nil hides them.
    public static func setEnemyHealth(_ enemy: HUDEnemyHealth?, runtime: SWFMovieRuntime) {
        guard let holder = runtime.node(atPath: enemyHealthPath, from: runtime.root) else {
            return
        }
        runtime.setDisplayProperty(.visible, of: holder, to: .boolean(enemy != nil))
        guard let enemy else { return }
        runtime.setDisplayProperty(.alpha, of: holder, to: .number(100))
        if let name = runtime.node(atPath: enemyNamePath, from: runtime.root) {
            runtime.setText(enemy.name, of: name)
        }
        runtime.callMovie(
            "SetEnemyHealthPercent",
            arguments: [.number(Double(percent(enemy.health)))]
        )
    }

    static func setMetersEnabled(_ enabled: Bool, runtime: SWFMovieRuntime) {
        setMetersVisible(enabled ? [.health, .magicka, .stamina] : [], runtime: runtime)
    }

    /// Shows the meters in `visible` and hides the rest.
    static func setMetersVisible(_ visible: Set<HUDModeClip>, runtime: SWFMovieRuntime) {
        for (clip, path) in meterPaths {
            guard let meter = runtime.node(atPath: path, from: runtime.root) else {
                continue
            }
            runtime.setDisplayProperty(.visible, of: meter, to: .boolean(visible.contains(clip)))
        }
    }

    /// The vanilla movie ships visible authoring samples in the item info, its
    /// divider bar, and the subtitles. Keep them inspectable without leaking them
    /// into normal gameplay before OpenSky publishes an item or a subtitle.
    static func setAuthoredPlaceholderTextEnabled(
        _ enabled: Bool,
        runtime: SWFMovieRuntime
    ) {
        setVisible(enabled, itemInfoPaths + [subtitlePath], runtime: runtime)
    }

    /// The weight, the value, and the field line of the crosshair's item, with their divider.
    static func setItemInfoVisible(_ visible: Bool, runtime: SWFMovieRuntime) {
        setVisible(visible, itemInfoPaths, runtime: runtime)
    }

    private static func setVisible(_ visible: Bool, _ paths: [String], runtime: SWFMovieRuntime) {
        for path in paths {
            guard let node = runtime.node(atPath: path, from: runtime.root) else {
                continue
            }
            runtime.setDisplayProperty(.visible, of: node, to: .boolean(visible))
        }
    }

    /// Pushes `mode` onto the movie's mode stack, or takes it off. Each element shows
    /// only when the top mode is among its modes.
    static func showElements(_ mode: HUDMode, _ show: Bool, runtime: SWFMovieRuntime) {
        call("ShowElements", [.string(mode.rawValue), .boolean(show)], runtime: runtime)
    }

    /// `item` fills the weight, the value, and the field line. What stays undefined, the
    /// movie leaves out.
    public static func setActivationPrompt(
        _ prompt: String?, item: HUDTargetItem? = nil, runtime: SWFMovieRuntime
    ) {
        let visible = prompt?.isEmpty == false
        call(
            "SetCrosshairTarget",
            [
                .boolean(visible),
                .string(prompt ?? ""),
                .boolean(visible),
                .boolean(false),
                .boolean(false),
                .boolean(true),
                item.map { .number(Double($0.weight)) } ?? .undefined,
                item.map { .number(Double($0.value)) } ?? .undefined,
                item?.stat.map { .number($0.value) } ?? .undefined,
                item?.stat.map { .string($0.label) } ?? .undefined
            ],
            runtime: runtime
        )
    }

    /// The picture of the key that activates, such as "E"; nil clears it.
    static func setActivateKey(_ name: String?, runtime: SWFMovieRuntime) {
        call("RefreshActivateButtonArt", [name.map { .string($0) } ?? .undefined], runtime: runtime)
    }

    /// The line of an automatic door, such as "To Skyrim", with no button beside it. The
    /// movie keeps the line and shows it again when the crosshair leaves its target.
    static func setLoadDoorLine(_ line: String?, runtime: SWFMovieRuntime) {
        call(
            "SetLoadDoorInfo", [.boolean(line != nil), .string(line ?? "")], runtime: runtime
        )
    }

    public static func setCompassMarkers(
        _ markers: [HUDCompassMarker],
        runtime: SWFMovieRuntime
    ) {
        guard let target = runtime.node(atPath: targetPath, from: runtime.root) else {
            runtime.runtime.noteMissing(targetPath)
            return
        }
        let values = markers.flatMap { marker -> [AS2Value] in
            guard let type = target.object.lookup(marker.kind.movieProperty)?.property.value else {
                return []
            }
            return [
                .number(Double(normalizedDegrees(marker.headingDegrees))),
                .number(Double(clampedPercent(marker.opacityPercent))),
                type,
                .number(Double(clampedPercent(marker.scalePercent)))
            ]
        }
        let movieArray = runtime.runtime.makeArray(values)
        target.object.assign(.object(movieArray), for: "CompassTargetDataA")
        runtime.markDirty()
        call("SetCompassMarkers", runtime: runtime)
    }

    public static func setCompassHeading(
        _ headingDegrees: Float,
        visible: Bool = true,
        runtime: SWFMovieRuntime
    ) {
        let heading = Double(normalizedDegrees(headingDegrees))
        call(
            "SetCompassAngle",
            [.number(heading), .number(heading), .boolean(visible)],
            runtime: runtime
        )
    }

    public static func normalizedDegrees(_ degrees: Float) -> Float {
        guard degrees.isFinite else {
            return 0
        }
        let remainder = degrees.truncatingRemainder(dividingBy: 360)
        return remainder < 0 ? remainder + 360 : remainder
    }

    /// The movie's meters count in percent, 0 to 100.
    private static func meter(
        _ name: String,
        value: Float,
        force: Bool,
        runtime: SWFMovieRuntime
    ) {
        call(name, [.number(Double(percent(value))), .boolean(force)], runtime: runtime)
    }

    private static func percent(_ fraction: Float) -> Float {
        clampedUnit(fraction) * 100
    }

    private static func call(
        _ name: String,
        _ arguments: [AS2Value] = [],
        runtime: SWFMovieRuntime
    ) {
        runtime.callMovie(name, atPath: targetPath, arguments: arguments)
    }

    private static func clampedPercent(_ percent: Float) -> Float {
        guard percent.isFinite else {
            return 0
        }
        return max(0, min(100, percent))
    }

    private static func clampedUnit(_ value: Float) -> Float {
        guard value.isFinite else {
            return 0
        }
        return max(0, min(1, value))
    }
}
