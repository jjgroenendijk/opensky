// The game maps a clip's event through the clip's own graph when the clip starts. A name
// the project's table knows but that graph does not declare is dropped with a warning.
// See docs/skyrim/animation/animation-events.md#annotations.

import OpenSkyBehavior
import OpenSkyFormatsCore

nonisolated enum ActorGraphDroppedEvents {
    /// The game's warning lines for `unmatched`, once per clip generator and name. `index`
    /// gives a name's number in the project's table; a name it does not hold is dropped
    /// with no message.
    static func warnings(
        _ unmatched: [BehaviorUnmatchedEvent], warned: inout Set<String>,
        index: (String) -> Int?
    ) -> [String] {
        var lines: [String] = []
        for event in unmatched {
            let head = event.name.split(separator: ".", maxSplits: 1).first.map(String.init)
                ?? event.name
            guard
                let number = index(event.name) ?? index(head),
                warned.insert("\(event.clipGenerator)|\(event.name)".lowercased()).inserted
            else { continue }
            lines.append(
                "\(event.clipGenerator): Could not find event \(number) (\(event.name)) in graph "
                    + "\(event.graph) "
            )
        }
        return lines
    }
}

extension ActorGraphCoordinator {
    func warnDropped(_ unmatched: [BehaviorUnmatchedEvent], by entry: Running) {
        guard !unmatched.isEmpty else { return }
        let instance = entry.instance
        let lines = ActorGraphDroppedEvents.warnings(
            unmatched, warned: &entry.project.warnedDrops
        ) { name in
            instance.declaresEvent(named: name) ? instance.events.index(of: name) ?? -1 : nil
        }
        for line in lines {
            Self.droppedEventLog.warning("[WARNING] \(line)")
        }
    }

    private static let droppedEventLog = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky", category: "ActorGraphs"
    )
}
