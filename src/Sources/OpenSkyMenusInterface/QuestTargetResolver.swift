import Foundation
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData

nonisolated public struct QuestTargetMarker: Equatable, Sendable {
    public var quest = FormID(0)
    public var objective: UInt16 = 0
    public let text: String
    /// The reference the marker stands on: the target, or what holds it.
    public let anchor: ReferenceKey
    public let position: SIMD3<Float>
    /// The first door of the route, on which the marker stands in place of the target.
    public var door: ReferenceKey?
    public var isDoor: Bool {
        door != nil
    }

    /// Where the world map shows the target, when not at `position`: the target itself
    /// for an exterior target, the exterior entrance of its interior chain otherwise.
    public var mapPosition: SIMD3<Float>?
    /// `QSTA` bit 0x01: a door the player may not pass costs nothing more.
    public var ignoresLocks = false

    public init(
        quest: FormID = FormID(0),
        objective: UInt16 = 0,
        text: String,
        anchor: ReferenceKey,
        position: SIMD3<Float>
    ) {
        self.quest = quest
        self.objective = objective
        self.text = text
        self.anchor = anchor
        self.position = position
    }
}

nonisolated extension QuestTargetMarker {
    public var compassTarget: QuestCompassTarget {
        QuestCompassTarget(reference: door ?? anchor, position: position, isDoor: isDoor)
    }
}

/// One quest marker on the compass: the target itself, or a door on its route.
nonisolated public struct QuestCompassTarget: Equatable, Sendable {
    /// The reference the marker stands on.
    public let reference: ReferenceKey
    public let position: SIMD3<Float>
    public let isDoor: Bool

    public init(reference: ReferenceKey, position: SIMD3<Float>, isDoor: Bool = false) {
        self.reference = reference
        self.position = position
        self.isDoor = isDoor
    }
}
