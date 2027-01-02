// What the OpenSkyBridge plugin reports from inside the Windows game, as it writes it to
// `state.json` (reference/bridge/, docs/opensky/tools/reference-game.md#the-bridge-plugin).

import Foundation
public import OpenSkyAgentControl
import OpenSkyFormatsCore

nonisolated public struct ReferenceBridgeState: Codable, Equatable, Sendable {
    var version: Int
    /// The name of the last command batch the game ran.
    public var batch: String
    public var mainMenu: Bool
    var loading: Bool
    public var position: [Float]?
    /// The console's angles: positive pitch looks down; heading 0 is north, clockwise.
    var pitchDegrees: Float?
    var headingDegrees: Float?
    var cellFormID: UInt32?
    /// The cell's editor ID; an exterior cell often has none.
    public var cell: String?
    public var interior: Bool?
    public var grid: [Int32]?
    var location: ReferenceLocation?
    public var worldspace: String?
    var worldspaceFormID: UInt32?
    var hour: Float?
    /// Days since the game's start, with the hour as the fraction; the moon phase follows it.
    var daysPassed: Float?
    var weatherFormID: UInt32?
    /// The `fov` console value, the horizontal angle at a 4:3 view.
    var worldFOV: Float?
    var firstPersonFOV: Float?
    var firstPerson: Bool?
    /// A seated first-person player's look angle against the heading, set by `seatlook`.
    var seatLookDegrees: Float?
    /// The open message box. The game waits until one of its buttons is pressed.
    public var dialog: ReferenceDialog?
    /// The reference `prid` picked. Later lines without a target act on it.
    var selected: ReferenceSelection?
    /// The playing scenes, while the player stands in the world.
    var scenes: [ReferenceScene]?
    var condition: ReferenceConditionAnswer?
    /// Each setting an `ini` line named, by `name:section`; nil when the game has none.
    var settings: [String: ReferenceSettingValue?]?
    /// The sun, moons, clouds, and wind, while the player stands in the world.
    var sky: ReferenceSky?
    /// The playing music type and the queue under it.
    var music: ReferenceMusic?
    var marker: ReferenceMarker?
    /// Each quest a `quest <EditorID>` line watches, by editor ID.
    public var quests: [String: ReferenceQuestState]?
    /// What the last `impact` line reached.
    public var impact: ReferenceImpactState?

    /// True once the player stands in a loaded cell, outside the main menu and loading.
    public var inWorld: Bool {
        !mainMenu && !loading && view != nil
    }

    /// The same view in OpenSky's angles, or nil while no player stands in a cell.
    public var view: ReferenceView? {
        guard
            let position, position.count == 3, let pitchDegrees, let headingDegrees,
            let hour, let place
        else { return nil }
        var view = ReferenceView(
            feet: SIMD3(position[0], position[1], position[2]),
            yawDegrees: ReferenceView.yaw(fromHeading: headingDegrees),
            pitchDegrees: -pitchDegrees,
            fovYDegrees: worldFOV.map(ReferenceView.fovY(fromSkyrimFOV:))
                ?? ReferenceView.defaultFOVYDegrees,
            gameHour: hour, place: place, weatherFormID: weatherFormID,
            firstPerson: firstPerson ?? true
        )
        view.interiorFormID = interior == true ? cellFormID : nil
        return view
    }

    private var place: ReferencePlace? {
        if interior == true {
            return cell.map { .interior(editorID: $0) }
        }
        guard let worldspace, let grid, grid.count == 2 else { return nil }
        return .exterior(worldspace: worldspace, grid: SIMD2(grid[0], grid[1]))
    }
}

/// A game setting's value: a switch or a number.
nonisolated public enum ReferenceSettingValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case number(Double)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try container.decodeIfType(Bool.self) {
            self = .bool(flag)
        } else {
            self = try .number(container.decode(Double.self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .bool(flag): try container.encode(flag)
        case let .number(value): try container.encode(value)
        }
    }
}

/// A watched quest in the Windows game: whether the game has it, whether it runs, and its
/// current stage.
nonisolated public struct ReferenceQuestState: Codable, Equatable, Sendable {
    public var found: Bool
    public var running: Bool?
    public var stage: Int?
}

/// The last `impact` line in the Windows game: whether its words read, whether the impact set
/// and the source exist, and whether the game played it.
nonisolated public struct ReferenceImpactState: Codable, Equatable, Sendable {
    public var parsed: Bool
    public var found: Bool
    public var played: Bool
}
