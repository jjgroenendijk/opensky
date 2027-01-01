// The `Actor.PathToReference` calls that wait for the walk they started to end
// (docs/skyrim/scripting/papyrus-actor-natives.md#pathtoreference). Pure: the caller passes
// the movement readouts each frame.

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

nonisolated public struct ScriptPathWaits: Equatable, Sendable {
    /// One call's walk, told from the actor's later ones by its command counts.
    private struct Walk: Equatable {
        let actor: ReferenceKey
        let commands: NPCMoveCommandCounts?
    }

    private var walks: [UInt64: Walk] = [:]

    public init() {}

    /// The pace of `afWalkRunPercent`, a share of the walk speed: a blend below 0 is slower
    /// than a walk.
    public static func walkRunBlend(ofWalkShare share: Float) -> Float {
        share - 1
    }

    /// `readout` is the actor's right after its walk started.
    public mutating func wait(
        _ token: UInt64, for actor: ReferenceKey, readout: NPCMovementReadout?
    ) {
        walks[token] = Walk(actor: actor, commands: readout?.commands)
    }

    /// Drops the waits whose walk ended: true when the actor arrived, and false when its path
    /// failed. A walk that was stopped or replaced is dropped with no answer, so its call never
    /// returns.
    public mutating func settle(_ readouts: [NPCMovementReadout]) -> [UInt64: Bool] {
        let actors = Dictionary(readouts.map { ($0.actor, $0) }) { first, _ in first }
        var answers: [UInt64: Bool] = [:]
        for (token, walk) in walks {
            guard let readout = actors[walk.actor] else { continue }
            guard readout.commands == walk.commands else {
                walks[token] = nil
                continue
            }
            guard let arrived = Self.outcome(of: readout.state) else { continue }
            answers[token] = arrived
            walks[token] = nil
        }
        return answers
    }

    var count: Int {
        walks.count
    }

    public var isEmpty: Bool {
        walks.isEmpty
    }

    private static func outcome(of state: NPCMovementState) -> Bool? {
        switch state {
        case .arrived: true
        case .gaveUp: false
        case .moving, .awaitingRepath, .turning, .halted, .facing, .ridden, .knockedBack: nil
        }
    }
}
