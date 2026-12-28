// Pure rules of the gameplay HUD: the prompt text, the compass values, and
// which parts of the movie a frame must refresh.

public import OpenSkyMenusInterface
public import OpenSkyWorldInterface
import simd

/// The values last sent to the movie, so a frame sends only what changed.
nonisolated public struct HUDSyncState: Equatable, Sendable {
    public var promptNeedsUpdate = false
    public var markersNeedUpdate = false
    public var lastCameraPosition: SIMD3<Float>?
    public var lastHeadingDegrees: Float?

    public init() {}
}

nonisolated public struct HUDFrameUpdate: Equatable, Sendable {
    public var prompt: Bool
    public var markers: Bool
    public var heading: Bool

    public var isEmpty: Bool {
        !prompt && !markers && !heading
    }
}

nonisolated public enum HUDCore {
    public static let scaleRange: ClosedRange<Float> = 0.5 ... 2

    /// The picture before the prompt's third line.
    static let diamond =
        "<img src='DiamondMarker' width='10' height='15' align='baseline' vspace='5'>"

    /// The verb, the name, and sometimes a third line. An automatic door's text is one line.
    static func prompt(for target: InteractionTarget?) -> String? {
        guard let interaction = target?.interaction, interaction.showsPrompt else {
            return nil
        }
        if let text = interaction.fixedPrompt {
            return text
        }
        if interaction.isAutomaticDoor {
            return "\(interaction.actionLabel) \(interaction.name)"
        }
        let detail = interaction.promptDetail.map { diamond + $0 } ?? ""
        return [interaction.actionLabel, interaction.name, detail]
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Yaw counts counter-clockwise from east (+X); a compass heading counts
    /// clockwise from north (+Y).
    public static func headingDegrees(_ yawRadians: Float) -> Float {
        HUDMovieBridge.normalizedDegrees(90 - yawRadians * 180 / .pi)
    }

    /// The game draws at most this many quest targets, and this many markers in all.
    static let maximumQuestTargets = 16
    static let maximumCompassMarkers = 48

    /// The interaction target as a location marker, each quest target, the player's
    /// own map marker, then the map markers near the player.
    public static func markers(
        for target: InteractionTarget?,
        questTargets: [QuestCompassTarget] = [],
        playerSet: SIMD3<Float>? = nil,
        locations: [CompassLocation] = [],
        cameraPosition: SIMD3<Float>
    ) -> [HUDCompassMarker] {
        let location = target.flatMap { target in
            !target.interaction.showsPrompt ? nil : heading(
                to: target.interaction.position,
                from: cameraPosition
            )
            .map { HUDCompassMarker(headingDegrees: $0, kind: .location) }
        }
        let quests = questTargets.prefix(maximumQuestTargets).compactMap { quest in
            heading(to: quest.position, from: cameraPosition).map {
                HUDCompassMarker(headingDegrees: $0, kind: quest.isDoor ? .questDoor : .quest)
            }
        }
        let custom = playerSet.flatMap { position in
            heading(to: position, from: cameraPosition)
                .map { HUDCompassMarker(headingDegrees: $0, kind: .playerSet) }
        }
        let places = locations.compactMap { place in
            heading(to: place.position, from: cameraPosition).map {
                HUDCompassMarker(
                    headingDegrees: $0, opacityPercent: place.opacityPercent,
                    kind: place.isKnown ? .location : .undiscovered
                )
            }
        }
        let all = (location.map { [$0] } ?? []) + quests + (custom.map { [$0] } ?? []) + places
        return Array(all.prefix(maximumCompassMarkers))
    }

    /// Nil when the point is straight above or below.
    static func heading(to point: SIMD3<Float>, from camera: SIMD3<Float>) -> Float? {
        let offset = point - camera
        guard simd_length_squared(SIMD2<Float>(offset.x, offset.y)) > 0.0001 else {
            return nil
        }
        return headingDegrees(atan2(offset.y, offset.x))
    }

    static func effectivePrompt(
        _ settings: HUDSettings,
        target: InteractionTarget?
    ) -> String? {
        settings.promptEnabled ? prompt(for: target) : nil
    }

    public static func effectiveMarkers(
        _ settings: HUDSettings,
        target: InteractionTarget?,
        questTargets: [QuestCompassTarget] = [],
        playerSet: SIMD3<Float>? = nil,
        locations: [CompassLocation] = [],
        cameraPosition: SIMD3<Float>
    ) -> [HUDCompassMarker] {
        guard settings.markersEnabled else { return [] }
        return markers(
            for: target, questTargets: questTargets, playerSet: playerSet,
            locations: locations, cameraPosition: cameraPosition
        )
    }

    /// A marker follows the camera, so it moves whenever the camera does while a
    /// target is set.
    public static func frameUpdate(
        sync: HUDSyncState,
        hasTarget: Bool,
        cameraPosition: SIMD3<Float>,
        heading: Float
    ) -> HUDFrameUpdate {
        HUDFrameUpdate(
            prompt: sync.promptNeedsUpdate,
            markers: sync.markersNeedUpdate
                || (hasTarget && cameraPosition != sync.lastCameraPosition),
            heading: heading != sync.lastHeadingDegrees
        )
    }

    /// A non-finite scale falls back to 1.
    public static func clampedScale(_ scale: Float) -> Float {
        let finite = scale.isFinite ? scale : 1
        return min(max(finite, scaleRange.lowerBound), scaleRange.upperBound)
    }
}
