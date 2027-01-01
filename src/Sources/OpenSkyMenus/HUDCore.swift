// Pure rules of the gameplay HUD: the prompt text, the compass values, and
// which parts of the movie a frame must refresh.

public import OpenSkyMenusInterface
import OpenSkyWorldInterface

/// The values last sent to the movie, so a frame sends only what changed.
nonisolated public struct HUDSyncState: Equatable, Sendable {
    public var promptNeedsUpdate = false
    public var markers: [HUDCompassMarker] = []
    /// One entry for each quest target, nil where no floating marker shows.
    public var floating: [HUDFloatingMarker?] = []
    public var lastHeadingDegrees: Float?

    public init() {}
}

nonisolated public struct HUDFrameUpdate: Equatable, Sendable {
    public var prompt: Bool
    public var markers: Bool
    public var floating: Bool
    public var heading: Bool

    public var isEmpty: Bool {
        !prompt && !markers && !floating && !heading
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

    static func effectivePrompt(
        _ settings: HUDSettings,
        target: InteractionTarget?
    ) -> String? {
        settings.promptEnabled ? prompt(for: target) : nil
    }

    static func frameUpdate(
        sync: HUDSyncState, markers: [HUDCompassMarker], floating: [HUDFloatingMarker?],
        heading: Float
    ) -> HUDFrameUpdate {
        let newMarkers = markers != sync.markers
        // The movie moves its markers to their place only when it gets the heading.
        return HUDFrameUpdate(
            prompt: sync.promptNeedsUpdate,
            markers: newMarkers,
            floating: floating != sync.floating,
            heading: newMarkers || heading != sync.lastHeadingDegrees
        )
    }

    /// A non-finite scale falls back to 1.
    public static func clampedScale(_ scale: Float) -> Float {
        let finite = scale.isFinite ? scale : 1
        return min(max(finite, scaleRange.lowerBound), scaleRange.upperBound)
    }
}
