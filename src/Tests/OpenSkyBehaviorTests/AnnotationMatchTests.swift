// A clip annotation reaches the graph and its listeners only by the game's match: the
// whole text, or else the part before the first dot with the rest as the payload
// (docs/skyrim/animation/animation-events.md#sources).

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct AnnotationMatchTests {
    private func graph(declaring events: [String]) throws -> BehaviorGraphInstance {
        let clip = try BehaviorFixture.splineClip(annotations: [
            (time: 0.1, text: "SoundPlay.NPCHumanClap"), (time: 0.1, text: "FootLeft"),
            (time: 0.1, text: "Unknown.Text"), (time: 0.1, text: "Undeclared")
        ])
        var table = BehaviorObjectTable()
        let root = table.add(
            BehaviorFixture.clipGenerator("clap", animationName: "clap"),
            at: 0x100
        )
        return BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(events: events),
            clips: BehaviorClipTable(byName: ["clap": clip])
        )
    }

    @Test func aDeclaredHeadRaisesItWithThePayloadAndListenersHearTheWholeText() throws {
        let graph = try graph(declaring: ["SoundPlay", "FootLeft"])
        graph.update(deltaTime: 0.05)
        let crossing = graph.update(deltaTime: 0.1)
        #expect(crossing.unboundEvents == ["SoundPlay.NPCHumanClap"])
        // An event raised in one update is active, and returned, on the next.
        let fired = graph.update(deltaTime: 0.1).firedEvents
            .map { "\($0.name ?? "")|\($0.payload ?? "")" }
        #expect(Set(fired) == ["SoundPlay|NPCHumanClap", "FootLeft|"])
    }

    @Test func anAnnotationNoFileDeclaresIsDropped() throws {
        let graph = try graph(declaring: ["FootLeft"])
        graph.update(deltaTime: 0.05)
        #expect(graph.update(deltaTime: 0.1).unboundEvents.isEmpty)
        #expect(graph.update(deltaTime: 0.1).firedEvents.compactMap(\.name) == ["FootLeft"])
    }
}
