// Who stands in each trigger volume, and the enter and leave events each volume still has
// to send. See docs/skyrim/physics/trigger-volumes.md#the-games-test.

public import OpenSkyFormatsESM

/// Each volume keeps its occupants and a queue of events. Any actor that overlaps a volume
/// and is not on its list enters, standing or moving; an occupant no longer found leaves.
/// A volume sends at most one queued event per frame.
nonisolated public struct TriggerOccupancy: Sendable {
    public private(set) var occupants: [ReferenceKey: Set<ReferenceKey>] = [:]
    public private(set) var queues: [ReferenceKey: [TriggerTransitionEvent]] = [:]

    public init() {}

    /// One frame. `inside` names, for each volume checked this frame, the actors whose bodies
    /// overlap it now. `crossed` names actors that passed through a volume during the frame
    /// without ending inside, which enter and then leave. A volume not in `checked` keeps its
    /// list and its queue as they are. The player is `ReferenceKey.player`; its events name
    /// no actor.
    public mutating func update(
        checked: Set<ReferenceKey>,
        inside: [ReferenceKey: Set<ReferenceKey>],
        crossed: [ReferenceKey: Set<ReferenceKey>] = [:]
    ) -> [TriggerTransitionEvent] {
        for volume in checked.sorted() {
            let before = occupants[volume] ?? []
            let now = inside[volume] ?? []
            let passed = (crossed[volume] ?? []).subtracting(now).subtracting(before)
            var events = now.union(passed).subtracting(before).sorted().map {
                Self.event(volume, .enter, $0)
            }
            events += before.subtracting(now).sorted().map { Self.event(volume, .leave, $0) }
            events += passed.sorted().map { Self.event(volume, .leave, $0) }
            if !events.isEmpty {
                queues[volume, default: []] += events
            }
            occupants[volume] = now.isEmpty ? nil : now
        }
        var sent: [TriggerTransitionEvent] = []
        for volume in queues.keys.sorted() {
            guard var queue = queues[volume], !queue.isEmpty else { continue }
            sent.append(queue.removeFirst())
            queues[volume] = queue.isEmpty ? nil : queue
        }
        // Enters first, so a script that hands over between two volumes sees the new one
        // before the old one lets go.
        return sent.filter { $0.phase == .enter } + sent.filter { $0.phase == .leave }
    }

    /// A cell unload: every queued event of `volumes` goes at once, then a leave for each
    /// occupant, and the volumes forget them.
    public mutating func release(_ volumes: Set<ReferenceKey>) -> [TriggerTransitionEvent] {
        var sent: [TriggerTransitionEvent] = []
        for volume in volumes.sorted() {
            sent += queues.removeValue(forKey: volume) ?? []
            sent += (occupants.removeValue(forKey: volume) ?? []).sorted().map {
                Self.event(volume, .leave, $0)
            }
        }
        return sent
    }

    /// Drops, with nothing sent, the list and queue of each volume not in `loaded`: a volume
    /// that a script disabled or deleted, whose 3D left the world. One that comes back starts
    /// with an empty list.
    public mutating func forget(keeping loaded: Set<ReferenceKey>) {
        occupants = occupants.filter { loaded.contains($0.key) }
        queues = queues.filter { loaded.contains($0.key) }
    }

    /// The volumes `actor` stands in.
    public func volumes(holding actor: ReferenceKey) -> Set<ReferenceKey> {
        Set(occupants.compactMap { $0.value.contains(actor) ? $0.key : nil })
    }

    private static func event(
        _ volume: ReferenceKey, _ phase: TriggerTransitionEvent.Phase, _ actor: ReferenceKey
    ) -> TriggerTransitionEvent {
        TriggerTransitionEvent(
            reference: volume,
            phase: phase,
            actor: actor == .player ? nil : actor
        )
    }
}
