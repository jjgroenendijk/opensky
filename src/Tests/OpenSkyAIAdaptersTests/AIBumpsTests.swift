// What counts as a bump: who touches whom, how fast, and from which side.
// docs/skyrim/combat/bump-reactions.md.

@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct AIBumpsTests {
    private static let farmer = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let horse = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    private let host = AIHost()
    private let session = FakeGameSessionPort()
    private var bumps: AIBumpsAdapter {
        AIWorldAdapter(game: host, stage: nil).bumps
    }

    init() {
        host.gameSession = session
        session.walkController.capsule = CombatActorObservation(
            key: .player, feet: .zero
        ).capsule
        session.locomotion.status.gaitValue = NamedGait.gait("walk")
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.farmer, feet: SIMD3(20, 0, 0))
        ]
    }

    @Test func aWalkingPlayerMakesASmallBumpAndAFastOneABigBump() throws {
        bumps.advanceBumps()
        let small = try #require(host.fakePackages.advanceBumpsCalls.last?.contacts.first)
        #expect(small.actor == Self.farmer && !small.isBig)
        #expect(small.actorFeet == SIMD3(20, 0, 0) && small.playerFeet == .zero)
        session.locomotion.status.horizontalVelocity = SIMD2(600, 0)
        bumps.advanceBumps()
        #expect(host.fakePackages.advanceBumpsCalls.last?.contacts.first?.isBig == true)
    }

    @Test func aRiddenHorseBumpsForThePlayer() throws {
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.farmer, feet: SIMD3(520, 0, 0)),
            CombatActorObservation(key: Self.horse, feet: SIMD3(500, 0, 0))
        ]
        bumps.advanceBumps()
        #expect(host.fakePackages.advanceBumpsCalls.last?.contacts.isEmpty == true)
        let vehicles = try #require(host.fakeVehicleWorld.vehicles as? FakeVehiclePort)
        vehicles.core.mounts[.player] = Self.horse
        bumps.advanceBumps()
        #expect(host.fakePackages.advanceBumpsCalls.last?.contacts.map(\.actor) == [Self.farmer])
    }

    @Test func theDirectionIsClockwiseFromTheActorsFacing() {
        let actor = CombatActorObservation(key: Self.farmer, feet: .zero)
        #expect(AIBumpsAdapter.direction(from: actor, to: SIMD3(0, 50, 0)) == 0)
        #expect(abs(AIBumpsAdapter.direction(from: actor, to: SIMD3(50, 0, 0)) - 90) < 0.01)
        #expect(abs(AIBumpsAdapter.direction(from: actor, to: SIMD3(-50, 0, 0)) - 270) < 0.01)
        let turned = CombatActorObservation(key: Self.farmer, feet: .zero, heading: .pi / 2)
        #expect(abs(AIBumpsAdapter.direction(from: turned, to: SIMD3(0, 50, 0)) - 270) < 0.01)
    }

    @Test func aReactionSpeaksPlaysItsIdleAndMoves() throws {
        host.fakePackages.advanceBumpsResult = [
            .speak(Self.farmer), .react(Self.farmer, direction: 90, isSmall: true),
            .move(Self.farmer, to: SIMD3(125, 0, 0))
        ]
        host.fakeStreamer.actors.moveActorResult = .started
        bumps.advanceBumps()
        #expect(host.fakeStreamer.actors.moveActorCalls.count == 1)
        #expect(host.fakeStoryWorld.sayOwnLineCalls.map(\.speaker) == [Self.farmer])
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        #expect(idles.reactCalls == [.bump(of: Self.farmer, direction: 90, isSmall: true)])
    }
}
