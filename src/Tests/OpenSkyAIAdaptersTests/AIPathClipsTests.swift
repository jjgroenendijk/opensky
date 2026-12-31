// The path clip hooks read the Path Start and Path End clips from the idles and raise the
// chosen event on the walker's graph.

@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct AIPathClipsTests {
    private static let walker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)

    @Test func theHooksReadTheClipsAndRaiseTheEvent() throws {
        let host = AIHost()
        let idles = FakeIdlePort()
        host.fakeIdleWorld.idles = idles
        let graphs = FakeActorGraphPort()
        host.fakeActorGraphWorld.graphs = graphs
        let hooks = AIPathClips.hooks(game: host)
        let motion = ReferenceMotionFacts(position: .zero)

        idles.loadedActionClipsResult = nil
        #expect(hooks.startClips(Self.walker, motion) == nil, "the clips still load")
        let table = try AnimationMotionTable(text: "7\n0.5\n1\n0.5 -90 50 0\n1\n0.5 0 0 0 1\n")
        let travel = try IdleClipTravel(#require(table.motions[7]))
        idles.loadedActionClipsResult = [(event: "NPCTurnToWalkLeft90", travel: travel)]
        let clips = hooks.startClips(Self.walker, motion)
        #expect(clips?.map(\.event) == ["NPCTurnToWalkLeft90"])
        #expect(clips?.first?.track.travel == SIMD2(-90, 50))
        #expect(idles.loadedActionClipsCalls.last?.action == AIPathClips.pathStartAction)
        #expect(hooks.endClips(Self.walker, motion)?.count == 1)
        #expect(idles.loadedActionClipsCalls.last?.action == AIPathClips.pathEndAction)

        // An actor whose project has no clip sets waits for nothing.
        #expect(hooks.prepare(Self.walker, "NPCTurnToWalkLeft90") == .ready)
        hooks.release(Self.walker)
        graphs.raiseResult = true
        #expect(hooks.play(Self.walker, "NPCTurnToWalkLeft90"))
        #expect(graphs.raiseCalls.last?.event == "NPCTurnToWalkLeft90")
    }
}
