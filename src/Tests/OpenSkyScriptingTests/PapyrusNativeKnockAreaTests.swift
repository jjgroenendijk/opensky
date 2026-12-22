// KnockAreaEffect over a synthetic cell: a lever that calls it, an actor at the origin
// 5 units away, and the player 997 units away.

import Foundation
import OpenSkyFormatsESM
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusNativeKnockAreaTests {
    private static let leverID: UInt32 = 0x0000_0A01
    private static let actorID: UInt32 = 0x0000_0A03

    private static func session() throws -> PapyrusWorldFixture.Session {
        let entries = try [
            PapyrusWorldFixture.referenceEntry(
                objectID: leverID, scripts: [], placement: SIMD3(3, 4, 0)
            ),
            PapyrusWorldFixture.actorEntry(objectID: actorID, base: 0x200, scripts: [])
        ]
        let session = PapyrusWorldFixture.session(objects: [], entries: entries)
        session.bridge.natives.perception.livePosition = { $0 == .player ? SIMD3(1000, 0, 0) : nil }
        return session
    }

    private static func key(_ id: UInt32) -> ReferenceKey {
        .plugin(name: PapyrusWorldFixture.pluginName, objectID: id)
    }

    private static func knock(
        _ session: PapyrusWorldFixture.Session, from id: UInt32, magnitude: Float, radius: Float
    ) -> PapyrusNativeResult {
        PapyrusWorldFixture.registry(for: session).invoke(PapyrusWorldFixture.methodCall(
            "ObjectReference", "KnockAreaEffect",
            receiver: session.world.objectHandle(for: key(id)),
            arguments: [.float(magnitude), .float(radius)]
        ))
    }

    @Test func theStaggerFallsOffWithTheSquareOfTheDistance() {
        #expect(PapyrusNativeFunctions.ActorRulesNatives.knockAreaStagger(
            1, distance: 5, radius: 10
        ) == 0.75)
        #expect(PapyrusNativeFunctions.ActorRulesNatives.knockAreaStagger(
            1, distance: 10, radius: 10
        ) == nil)
    }

    @Test func eachActorInTheRadiusStaggersAndNoneIsKnockedDown() throws {
        let session = try Self.session()
        let trapWorld = FakeTrapWorld()
        session.bridge.ports.trapWorld = trapWorld
        #expect(Self.knock(session, from: Self.leverID, magnitude: 1, radius: 10)
            == .returned(.none))
        #expect(trapWorld.staggers.map(\.actor) == [Self.key(Self.actorID)])
        #expect(trapWorld.staggers.first?.magnitude == 0.75)
        #expect(trapWorld.knockdowns.isEmpty)

        trapWorld.staggers = []
        trapWorld.incomingStaggerScale[Self.key(Self.actorID)] = 2
        _ = Self.knock(session, from: Self.leverID, magnitude: 1, radius: 2000)
        let strengths = Dictionary(uniqueKeysWithValues: trapWorld.staggers.map {
            ($0.actor, $0.magnitude)
        })
        #expect(strengths[Self.key(Self.actorID)] == 1)
        #expect(abs((strengths[.player] ?? 0) - 0.7515) < 0.001)
    }

    @Test func anActorBelowFullAIDetailDoesNotStagger() throws {
        let session = try Self.session()
        let trapWorld = FakeTrapWorld()
        trapWorld.lowDetailActors = [Self.key(Self.actorID)]
        session.bridge.ports.trapWorld = trapWorld
        _ = Self.knock(session, from: Self.leverID, magnitude: 1, radius: 2000)
        #expect(trapWorld.staggers.map(\.actor) == [.player])
    }

    @Test func anActorThatStaggersAlreadyKeepsItsStagger() throws {
        let session = try Self.session()
        let trapWorld = FakeTrapWorld()
        trapWorld.refusingActors = [Self.key(Self.actorID)]
        session.bridge.ports.trapWorld = trapWorld
        _ = Self.knock(session, from: Self.leverID, magnitude: 1, radius: 10)
        #expect(trapWorld.staggers.isEmpty)
    }

    @Test func theCallerAndAnActorWithNoStrengthLeftAreSkipped() throws {
        let session = try Self.session()
        let trapWorld = FakeTrapWorld()
        session.bridge.ports.trapWorld = trapWorld
        _ = Self.knock(session, from: Self.actorID, magnitude: 1, radius: 10)
        #expect(trapWorld.staggers.isEmpty)
        _ = Self.knock(session, from: Self.leverID, magnitude: -1, radius: 10)
        #expect(trapWorld.staggers.isEmpty)
        trapWorld.incomingStaggerScale[Self.key(Self.actorID)] = 0
        _ = Self.knock(session, from: Self.leverID, magnitude: 1, radius: 10)
        #expect(trapWorld.staggers.isEmpty)
    }
}
