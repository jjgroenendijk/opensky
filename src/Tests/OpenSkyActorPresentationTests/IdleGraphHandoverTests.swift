// A held idle that started before its actor's graph ran goes to the graph once it
// runs (docs/skyrim/animation/idle-runtime.md#playback).

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import Testing

@MainActor
@Suite("Idle graph handover")
struct IdleGraphHandoverTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 1)

    private static func playing(end: Float = .infinity) throws -> IdleCoordinator.Playing {
        let spline = try BehaviorFixture.splineClip(boneIndex: 0)
        let clip = ActorAnimationClip(
            skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
            binding: spline.binding
        )
        return IdleCoordinator.Playing(
            clip: clip, start: 0, end: end, hasProp: false, graphEvent: "IdleCartPrisonerCIdle"
        )
    }

    private static func world(graphRuns: Bool, takes: Bool = true) -> PairedIdleWorld {
        let world = PairedIdleWorld()
        world.ownGraphs = graphRuns ? [actor] : []
        world.takesEvent = takes ? [actor] : []
        return world
    }

    @Test func aHeldIdleGoesToTheGraphOnceItRuns() throws {
        let world = Self.world(graphRuns: false)
        let idles = IdleCoordinator(world: world, data: nil)
        var playing = try Self.playing()
        idles.handToGraph(&playing, on: Self.actor)
        #expect(!playing.throughGraph)
        #expect(world.raised.isEmpty)

        world.ownGraphs = [Self.actor]
        idles.handToGraph(&playing, on: Self.actor)
        #expect(playing.throughGraph)
        #expect(world.raised.map(\.event) == ["IdleCartPrisonerCIdle"])
        // The graph has the idle now, so the event is not sent again.
        idles.handToGraph(&playing, on: Self.actor)
        #expect(world.raised.count == 1)
    }

    @Test func aGraphThatRefusesTheEventLeavesTheClipPlaying() throws {
        let world = Self.world(graphRuns: true, takes: false)
        var playing = try Self.playing()
        IdleCoordinator(world: world, data: nil).handToGraph(&playing, on: Self.actor)
        #expect(!playing.throughGraph)
    }

    /// An idle that ends by itself, and the player's, stay with the idle runtime.
    @Test func onlyAHeldIdleOfAnNPCIsHandedOver() throws {
        let world = Self.world(graphRuns: true)
        world.ownGraphs.insert(.player)
        world.takesEvent.insert(.player)
        let idles = IdleCoordinator(world: world, data: nil)
        var ending = try Self.playing(end: 10)
        idles.handToGraph(&ending, on: Self.actor)
        var players = try Self.playing()
        idles.handToGraph(&players, on: .player)
        #expect(!ending.throughGraph && !players.throughGraph)
        #expect(world.raised.isEmpty)
    }

    @Test func onlyAFurnitureSourcePlaysTheSeatIdle() throws {
        let idles = IdleCoordinator(world: nil, data: nil)
        #expect(!idles.playsSeatIdle(Self.actor))
        var playing = try Self.playing()
        playing.source = "IdleExecutionerAlduinReactionDeath"
        idles.sessions[Self.actor] = IdleCoordinator.Session(playing: playing)
        #expect(!idles.playsSeatIdle(Self.actor))
        idles.sessions[Self.actor]?.playing?.source = "furniture entry"
        #expect(idles.playsSeatIdle(Self.actor))
    }

    /// A refused `PlayIdle` stops the current idle only when the graph's `bForceIdleStop`
    /// is true (docs/skyrim/animation/idle-runtime.md#papyrus-playidle).
    @Test func aRefusalStopsTheIdleOnlyWithForceIdleStop() throws {
        let world = Self.world(graphRuns: true)
        let idles = IdleCoordinator(world: world, data: nil)
        idles.sessions[Self.actor] = try IdleCoordinator.Session(playing: Self.playing(end: 10))
        #expect(idles.forcingIdleStop(.conditions, on: Self.actor) == .conditions)
        #expect(idles.sessions[Self.actor] != nil)
        world.graphFlags.insert("bForceIdleStop")
        #expect(idles.forcingIdleStop(.conditions, on: Self.actor) == .conditions)
        #expect(idles.sessions[Self.actor] == nil)
    }
}
