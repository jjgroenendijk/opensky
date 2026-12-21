// The warning for a clip event the project knows but the clip's own graph does not declare.

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import Testing

struct ActorGraphDroppedEventsTests {
    private static let table = ["soundplay": 3, "weaponswing": 7]

    private static func event(
        _ name: String,
        graph: String = "1hm_behavior"
    ) -> BehaviorUnmatchedEvent {
        BehaviorUnmatchedEvent(clipGenerator: "1HM_AttackRight", name: name, graph: graph)
    }

    private static func warnings(
        _ unmatched: [BehaviorUnmatchedEvent], warned: inout Set<String>
    ) -> [String] {
        ActorGraphDroppedEvents.warnings(unmatched, warned: &warned) { table[$0.lowercased()] }
    }

    @Test func aNameTheProjectKnowsWarnsOnceInTheGamesWords() {
        var warned = Set<String>()
        let lines = Self.warnings(
            [
                Self.event("WeaponSwing"),
                Self.event("SoundPlay.NPCHumanClap"),
                Self.event("FootLeft")
            ],
            warned: &warned
        )
        #expect(lines == [
            "1HM_AttackRight: Could not find event 7 (WeaponSwing) in graph 1hm_behavior ",
            "1HM_AttackRight: Could not find event 3 (SoundPlay.NPCHumanClap) in graph "
                + "1hm_behavior "
        ])
        #expect(Self.warnings([Self.event("weaponswing")], warned: &warned).isEmpty)
    }

    @Test func aGraphWithNoNameLeavesItEmpty() {
        var warned = Set<String>()
        let lines = Self.warnings([Self.event("WeaponSwing", graph: "")], warned: &warned)
        #expect(lines.first?.hasSuffix("in graph  ") == true)
    }
}
