// Which clip annotations the behaviour graphs of their own project wait for. The
// graph raises a declared annotation as an event, so a graph that listens acts on it
// without the engine. `openskycli gaps` counts such an event as done (docs/opensky/tools/gaps.md).

import Foundation

nonisolated enum HKBEventListeners {
    /// The event ids the object waits for: a transition and its trigger and initiate
    /// windows, a state machine's own events, and the nodes that switch or count on one.
    static func eventIDs(of object: any HKBClass) -> [Int] {
        switch object {
        case let array as HKBStateMachineTransitionInfoArray:
            array.transitions.flatMap { transition in
                [transition.eventId]
                    + intervalIDs(transition.triggerInterval)
                    + intervalIDs(transition.initiateInterval)
            }
        case let machine as HKBStateMachine:
            [
                machine.returnToPreviousStateEventId, machine.randomTransitionEventId,
                machine.transitionToNextHigherStateEventId,
                machine.transitionToNextLowerStateEventId
            ]
        case let modifier as HKBEventDrivenModifier:
            [modifier.activateEventId, modifier.deactivateEventId]
        case let generator as HKBPoseMatchingGenerator:
            [generator.startPlayingEventId, generator.startMatchingEventId]
        case let modifier as BSEventEveryNEventsModifier:
            [modifier.eventToCheckFor.id]
        case let generator as BSCyclicBlendTransitionGenerator:
            [generator.eventToFreezeBlendValue.id, generator.eventToCrossBlend.id]
        default:
            []
        }
    }

    private static func intervalIDs(_ interval: HKBStateMachineTimeInterval) -> [Int] {
        [interval.enterEventId, interval.exitEventId]
    }
}

/// Clip annotations and graph listeners, grouped by project. A project is the folder
/// above `animations` or `behaviors`, such as `meshes\actors\canine\` for both
/// `canine\animations` and `canine\behaviors wolf`.
nonisolated public struct HKXAnnotationHearing: Sendable {
    /// Project -> annotation texts its clips carry, in lower case.
    private var annotations: [String: Set<String>] = [:]
    /// Project -> event names its graphs wait for, in lower case.
    private var listened: [String: Set<String>] = [:]
    /// Project -> event names its graphs declare, in lower case.
    private var declared: [String: Set<String>] = [:]

    public init() {}

    mutating func addAnnotation(_ text: String, clipPath: String) {
        annotations[Self.project(of: clipPath), default: []].insert(text.lowercased())
    }

    mutating func addListened(_ names: [String], graphPath: String) {
        listened[Self.project(of: graphPath), default: []]
            .formUnion(names.map { $0.lowercased() })
    }

    mutating func addDeclared(_ names: [String], graphPath: String) {
        declared[Self.project(of: graphPath), default: []]
            .formUnion(names.map { $0.lowercased() })
    }

    /// The annotation texts, in lower case, that no graph of their project declares, by
    /// the whole text or by the part before the first dot. The game drops them
    /// (docs/skyrim/animation/animation-events.md#sources). A project with no graph is skipped.
    public func silencedAnnotations() -> Set<String> {
        var silenced = Set<String>()
        for (project, texts) in annotations {
            guard let names = declared[project] else { continue }
            for text in texts where !names.contains(text) {
                let head = text.split(separator: ".", maxSplits: 1).first.map(String.init)
                if text.contains("."), let head, names.contains(head) {
                    continue
                }
                silenced.insert(text)
            }
        }
        return silenced
    }

    /// The folded events (`event(_:)`), in lower case, that a graph of the
    /// clip's own project waits for. A paired clip has its own folder, so no graph hears it.
    public func heardEvents() -> Set<String> {
        var heard = Set<String>()
        for (project, texts) in annotations {
            guard let names = listened[project] else { continue }
            for text in texts.intersection(names) {
                heard.insert(Self.event(text).lowercased())
            }
        }
        return heard
    }

    /// The folded events, in lower case, that the graphs of `projects` wait for.
    /// An effect's graph hears the events of the actor it is on, whatever their folder.
    public func listenedEvents(inProjects projects: Set<String>) -> Set<String> {
        Set(projects.flatMap { listened[$0] ?? [] }.map { Self.event($0).lowercased() })
    }

    public static func project(of path: String) -> String {
        let parts = path.lowercased().split(separator: "\\", omittingEmptySubsequences: false)
        let cut = parts.firstIndex { $0 == "animations" || $0.hasPrefix("behaviors") }
            ?? max(parts.count - 1, 0)
        return parts[..<cut].map { $0 + "\\" }.joined()
    }

    /// `SoundPlay.NPCFootstep` and `PIE@SGVF|x` keep only their event part.
    static func event(_ text: String) -> String {
        guard let cut = text.firstIndex(where: { $0 == "." || $0 == "@" }) else { return text }
        return text[..<cut] + ".*"
    }
}
