// The start-move hooks read the Path Start clips from the idles and raise the chosen
// event on the walker's graph.

@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct AIStartMovesTests {
    private static let walker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)

    @Test func theHooksReadTheClipsAndRaiseTheEvent() {
        let host = AIHost()
        let idles = FakeIdlePort()
        host.fakeIdleWorld.idles = idles
        let graphs = FakeActorGraphPort()
        host.fakeActorGraphWorld.graphs = graphs
        let hooks = AIStartMoves.hooks(game: host)
        let motion = ReferenceMotionFacts(position: .zero)

        idles.loadedActionClipsResult = nil
        #expect(hooks.clips(Self.walker, motion) == nil, "the clips still load")
        var travel = IdleClipTravel(travel: SIMD3(-90, 50, 0), seconds: 0.5)
        travel.turn = 1.2
        idles.loadedActionClipsResult = [(event: "NPCTurnToWalkLeft90", travel: travel)]
        let clips = hooks.clips(Self.walker, motion)
        #expect(clips?.map(\.event) == ["NPCTurnToWalkLeft90"])
        #expect(clips?.first?.travel == SIMD2(-90, 50))
        #expect(idles.loadedActionClipsCalls.last?.action == AIStartMoves.pathStartAction)

        // An actor whose project has no clip sets waits for nothing.
        #expect(hooks.prepare(Self.walker, "NPCTurnToWalkLeft90") == .ready)
        hooks.release(Self.walker)
        graphs.raiseResult = true
        #expect(hooks.play(Self.walker, "NPCTurnToWalkLeft90"))
        #expect(graphs.raiseCalls.last?.event == "NPCTurnToWalkLeft90")
    }
}
