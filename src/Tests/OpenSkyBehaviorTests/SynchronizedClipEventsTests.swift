// A synchronized clip raises only its own half's events, without their prefix, and
// passes `PairEnd` as it is.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct SynchronizedClipEventsTests {
    private static let riderEvents: Set = [
        "pairedStop", "HorseExitOut", "SoundPlay.NPCHorseMount", "PairEnd", "NPCfoo"
    ]

    private func own(_ name: String, prefix: String) -> String? {
        SynchronizedClipEvents.ownEvent(name, prefix: prefix) { Self.riderEvents.contains($0) }
    }

    @Test func theLeadHalfDropsItsDefaultPrefix() {
        #expect(own("NPCpairedStop", prefix: "") == "pairedStop")
        #expect(own("NPCHorseExitOut", prefix: "") == "HorseExitOut")
        #expect(own("NPCSoundPlay.NPCHorseMount", prefix: "") == "SoundPlay.NPCHorseMount")
    }

    @Test func theOtherHalfDropsItsStoredPrefix() {
        #expect(own("2_pairedStop", prefix: "2_") == "pairedStop")
        #expect(own("NPCpairedStop", prefix: "2_") == nil)
    }

    @Test func plainUndeclaredAndBarePrefixEventsAreDropped() {
        #expect(own("SoundPlay.NPCHorseMount", prefix: "") == nil)
        #expect(own("NPCunknown", prefix: "") == nil)
        #expect(own("NPC", prefix: "") == nil)
    }

    @Test func pairEndPassesUnchangedWhenDeclared() {
        #expect(own("PairEnd", prefix: "2_") == "PairEnd")
        #expect(own("2_PairEnd", prefix: "2_") == "PairEnd")
        #expect(SynchronizedClipEvents.ownEvent("PairEnd", prefix: "") { _ in false } == nil)
    }

    @Test func everyMatchIsCaseSensitiveAndThePrefixComesOffOnce() {
        #expect(own("pairend", prefix: "") == nil)
        #expect(own("npcpairedStop", prefix: "") == nil)
        #expect(own("NPCpairedstop", prefix: "") == nil)
        #expect(own("NPCNPCfoo", prefix: "") == "NPCfoo")
        #expect(own("NPCNPCNPCfoo", prefix: "") == nil)
    }
}

/// The filter inside a running graph: a synchronized clip's triggers and annotations.
struct SynchronizedClipGraphEventsTests {
    private static let events = [
        "NPCpairedStop", "pairedStop", "SoundPlay.X", "Other", "NPCSoundPlay.X"
    ]

    private func graph() throws -> BehaviorGraphInstance {
        let clip = try BehaviorFixture.splineClip(annotations: [
            (time: 0.5, text: "NPCSoundPlay.X"), (time: 0.5, text: "SoundPlay.X")
        ])
        var table = BehaviorObjectTable()
        let triggers = table.add(BehaviorFixture.clipTriggers([
            BehaviorTriggerSpec(localTime: 0.5, eventId: 0),
            BehaviorTriggerSpec(localTime: 0.5, eventId: 3)
        ]), at: 0x80)
        let inner = table.add(
            BehaviorFixture.clipGenerator("mount", animationName: "mount", triggers: triggers),
            at: 0x100
        )
        let root = table.add(
            BSSynchronizedClipGenerator(
                node: BehaviorFixture.nodeHeader("sync"), clipGenerator: inner,
                syncAnimPrefix: nil, syncClipIgnoreMarkPlacement: false, getToMarkTime: 0,
                markErrorThreshold: 0, leadCharacter: true, reorientSupportChar: false,
                applyMotionFromRoot: false, animationBindingIndex: -1, unresolved: []
            ),
            at: 0x150
        )
        return BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(events: Self.events),
            clips: BehaviorClipTable(byName: ["mount": clip])
        )
    }

    @Test func theLeadHearsOnlyItsOwnEventsWithoutThePrefix() throws {
        let graph = try graph()
        graph.update(deltaTime: 0.6)
        let fired = graph.update(deltaTime: 0.1).firedEvents.compactMap(\.name)
        #expect(Set(fired) == ["pairedStop", "SoundPlay.X"])
        #expect(graph.unboundEvents.isEmpty)
    }
}
