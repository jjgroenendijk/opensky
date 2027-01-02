// AGRF chunk: the graphs of an actor come back, and a session without one writes no chunk.

import Foundation
import OpenSkyBehavior
import OpenSkyFormatsESM
@testable import OpenSkySave
import OpenSkySaveFixtures
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ActorGraphSaveTests {
    private static let bandit = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)

    private static var graph: BehaviorSavedGraph {
        var inner = BehaviorSavedGraph.Blend()
        inner.fromStateId = 4
        var blend = BehaviorSavedGraph.Blend()
        blend.fromStateId = 2
        blend.elapsed = 0.25
        blend.duration = 0.5
        blend.blendCurve = 1
        blend.effectFlags = 3
        blend.transitionFlags = 0x400
        blend.priority = -1
        blend.delayedStateId = 7
        blend.silent = .from
        var child = BehaviorSavedGraph()
        child.file = "mt_behavior.hkx"
        child.sequences = [.init(name: "mcharge", seconds: 1.5)]
        var graph = BehaviorSavedGraph()
        graph.machines = [.init(
            node: .init(name: "root", ordinal: 1), currentStateId: 7, previousStateId: -1,
            hasSentExit: true, blends: [blend, inner]
        )]
        graph.clips = [.init(
            node: .init(name: "walk"), localTime: 0.75, phase: 0.5, playsBack: true, cycleCount: 3
        )]
        graph.modifiers = [.init(node: .init(name: "look"), isOn: true, values: [0.5, -1])]
        graph.references = [.init(name: "mt")]
        graph.variables = [
            .init(name: "bOn", value: .bool(true)), .init(name: "iState", value: .int(-5)),
            .init(name: "Speed", value: .real(370)),
            .init(name: "Target", value: .quad(SIMD4(1, 2, 3, 4)))
        ]
        graph.children = [child]
        return graph
    }

    private static func encoded(_ saved: SavedActorGraphs) -> Data {
        OpenSkySaveFixture.encode(OpenSkySaveFixture.snapshot(
            [OpenSkySaveFixture.entry(key: bandit, cell: nil, components: [saved.erased])],
            bystanderCell: OpenSkySaveFixture.riverwood
        ))
    }

    @Test func theGraphsSurviveAnEncodeAndDecode() throws {
        let saved = SavedActorGraphs(
            project: "Actors\\Bear\\Bear.hkx", graphs: [Self.graph, BehaviorSavedGraph()],
            motion: [.moving, .inAir]
        )
        let file = try OpenSkySaveDecoder.decode(Self.encoded(saved))
        #expect(file.snapshot[Self.bandit]?.component(SavedActorGraphs.self) == saved)
    }

    @Test func graphsThatNestWithoutEndAreRefused() {
        var graph = BehaviorSavedGraph()
        for _ in 0 ..< 40 {
            var parent = BehaviorSavedGraph()
            parent.children = [graph]
            graph = parent
        }
        let data = Self.encoded(SavedActorGraphs(project: "a", graphs: [graph], motion: []))
        #expect(throws: OpenSkySaveError.self) { try OpenSkySaveDecoder.decode(data) }
    }

    @Test func onlyTheSameProjectAndCountFit() {
        let saved = SavedActorGraphs(project: "A.hkx", graphs: [Self.graph], motion: [])
        #expect(saved.graphs(for: "a.HKX", count: 1) != nil)
        #expect(saved.graphs(for: "a.hkx", count: 2) == nil)
        #expect(saved.graphs(for: "b.hkx", count: 1) == nil)
    }

    @Test func noGraphWritesNoChunk() {
        let snapshot = OpenSkySaveFixture.snapshot(
            [], bystanderCell: OpenSkySaveFixture.riverwood
        )
        #expect(OpenSkySaveFixture.encode(snapshot).range(of: Data("AGRF".utf8)) == nil)
    }
}
