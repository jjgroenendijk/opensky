// The idle world asks the graphs of an actor for the clip set an idle needs.

import Foundation
import OpenSkyActorAdapters
import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct ActorIdleClipSetTests {
    private let host = ActorHost()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    /// The player's clip sets are asked for through its two graphs, an NPC's through its own.
    @Test func idlesReachTheClipSetsOfTheirActor() throws {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        #expect(idles.prepareIdle("IdleLute", isInstantEntry: false, on: .player), "no session")
        #expect(idles.prepareIdle("IdleLute", isInstantEntry: false, on: Self.actor), "no graph")
        idles.prepareFurniture("IdleLute", on: Self.actor)
        idles.idleStopped(on: Self.actor, isInstant: false)

        let session = FakeGameSessionPort()
        let bridge = FakeLocomotionBridgePort()
        session.locomotion = bridge
        host.gameSession = session
        #expect(!idles.prepareIdle("IdleLute", isInstantEntry: true, on: .player))
        idles.idleStopped(on: .player, isInstant: true)
        #expect(bridge.prepareIdleCalls.map(\.isInstantEntry) == [true])
        #expect(bridge.idleStoppedCalls == [true])

        var table = BehaviorObjectTable()
        let root = table.add(BehaviorFixture.clipGenerator("idle", animationName: "idle"), at: 16)
        let graph = BehaviorFixture.instance(root: root, table: table)
        let setData = [
            "1", "ManData\\Man.txt", "1", "lute", "V3", "1", "IdleLute", "0", "0", "0", ""
        ].joined(separator: "\r\n")
        let library = ClipSetLibrary(files: InMemoryFileSource(
            files: [ClipSetLibrary.path: Data(setData.utf8)]
        ))
        graph.clipSets = try ActorClipSets(
            project: #require(library.sets(ofProject: "man.hkx", clipPaths: [])),
            source: InstallBehaviorClipSource(fileSystem: InMemoryFileSource(), paths: [])
        )
        let graphs = FakeActorGraphPort()
        graphs.instanceResult = graph
        host.fakeActorGraphWorld.graphs = graphs
        idles.prepareFurniture("IdleLute", on: Self.actor)
        #expect(graph.clipSets?.names == ["furniture": "lute"])
        idles.prepareFurniture(nil, on: Self.actor)
        #expect(graph.clipSets?.names.isEmpty == true)
        #expect(idles.prepareIdle("IdleLute", isInstantEntry: false, on: Self.actor))
        #expect(graph.clipSets?.names == ["idle": "lute"])
        idles.idleStopped(on: Self.actor, isInstant: false)
        graph.update(deltaTime: 2)
        #expect(graph.clipSets?.names.isEmpty == true)
    }
}
