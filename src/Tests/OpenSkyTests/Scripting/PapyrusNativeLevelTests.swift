// The character-level natives: `Actor.GetLevel` and the two SKSE perk-point
// functions over a live level runtime, plus the refusals a script must tell
// apart. One bridge closure answers both perk-point natives, with a zero delta
// as the read, as the session wires it.

import Foundation
@testable import OpenSkyActors
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyProgression
@testable import OpenSkyProgressionInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusNativeLevelTests {
    private struct Fixture {
        let session: PapyrusWorldFixture.Session
        let registry: PapyrusNativeRegistry
        let levels: PlayerLevelRuntime
        let playerHandle: PapyrusObjectHandle?
    }

    private static func fixture(wired: Bool = true) -> Fixture {
        let session = PapyrusWorldFixture.session(objects: [], entries: [])
        let values = ActorValueRuntime(
            store: session.worldState,
            baselines: ActorValueBaselineResolver(
                fallback: ActorValueBaseline(
                    maximums: ActorValues(repeating: 100),
                    regenPercentPerSecond: .zero
                )
            )
        )
        session.bridge.natives.actor.actorValueRuntime = { values }
        let levels = PlayerLevelRuntime(values: values)
        if wired {
            session.bridge.natives.progression.modifyPerkPoints = { delta in
                levels.modifyPerkPoints(by: delta).perkPoints
            }
        }
        return Fixture(
            session: session,
            registry: PapyrusWorldFixture.registry(for: session),
            levels: levels,
            playerHandle: session.world.objectHandle(for: .player)
        )
    }

    @discardableResult
    private func game(
        _ functionName: String,
        _ fixture: Fixture,
        arguments: [PapyrusValue] = [],
        returnType: PapyrusType = .none
    ) -> PapyrusNativeResult {
        fixture.registry.invoke(PapyrusNativeCall(
            kind: .staticFunction,
            scriptName: "Game",
            functionName: functionName,
            receiver: nil,
            arguments: arguments,
            returnType: returnType
        ))
    }

    /// "The actor's current level." A fresh player is level 1, and levelling
    /// moves the number the native reports.
    @Test func getLevelReportsThePlayersCharacterLevel() throws {
        let fixture = Self.fixture()
        let receiver = try #require(fixture.playerHandle)

        #expect(
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Actor", "GetLevel", receiver: receiver, returnType: .integer
            )) == .returned(.integer(1))
        )

        fixture.levels.award(characterExperience: 400)
        while fixture.levels.levelsReady > 0 {
            fixture.levels.applyNextLevel()
        }

        #expect(
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Actor", "GetLevel", receiver: receiver, returnType: .integer
            )) == .returned(.integer(4))
        )
    }

    /// A receiver with no world identity is a refusal with a reason rather than
    /// a level of zero.
    @Test func getLevelRefusesAReceiverWithNoActor() {
        let fixture = Self.fixture()

        let result = fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "Actor", "GetLevel", receiver: nil, returnType: .integer
        ))

        #expect(PapyrusWorldFixture.isInvalidArguments(result))
    }

    /// "Returns the number of perk points available to the player."
    @Test func getPerkPointsReadsThePool() {
        let fixture = Self.fixture()
        fixture.levels.award(characterExperience: 400)
        while fixture.levels.levelsReady > 0 {
            fixture.levels.applyNextLevel()
        }

        #expect(
            game("GetPerkPoints", fixture, returnType: .integer) == .returned(.integer(3))
        )
    }

    /// The wiki's own examples: `Game.ModPerkPoints(1)` and
    /// `Game.ModPerkPoints(-3)`.
    @Test func modPerkPointsAddsAndRemoves() {
        let fixture = Self.fixture()

        #expect(game("ModPerkPoints", fixture, arguments: [.integer(5)]) == .returned(.none))
        #expect(game("GetPerkPoints", fixture, returnType: .integer) == .returned(.integer(5)))

        game("ModPerkPoints", fixture, arguments: [.integer(-3)])

        #expect(game("GetPerkPoints", fixture, returnType: .integer) == .returned(.integer(2)))
        #expect(fixture.levels.perkPoints == 2)
    }

    /// "Final values can not exceed 255."
    @Test func modPerkPointsClampsToTheDocumentedCeiling() {
        let fixture = Self.fixture()

        game("ModPerkPoints", fixture, arguments: [.integer(1000)])

        #expect(game("GetPerkPoints", fixture, returnType: .integer) == .returned(.integer(255)))
    }

    /// A missing or mistyped argument is refused rather than read as zero.
    @Test func modPerkPointsRefusesAMissingCount() {
        let fixture = Self.fixture()

        #expect(PapyrusWorldFixture.isInvalidArguments(game("ModPerkPoints", fixture)))
    }

    /// The vanilla native the Dragonborn altar refunds a tree with.
    @Test func addPerkPointsAddsToThePool() {
        let fixture = Self.fixture()

        #expect(game("AddPerkPoints", fixture, arguments: [.integer(4)]) == .returned(.none))
        #expect(fixture.levels.perkPoints == 4)
        #expect(PapyrusWorldFixture.isInvalidArguments(game("AddPerkPoints", fixture)))
        #expect(PapyrusWorldFixture.isInvalidArguments(
            game("AddPerkPoints", Self.fixture(wired: false), arguments: [.integer(1)])
        ))
    }

    /// "Negative values are ignored" by `AddPerkPoints`; a negative `SetPerkPoints`
    /// wraps to the 255 cap.
    @Test func negativePerkPointCountsFollowTheWiki() {
        let fixture = Self.fixture()
        game("AddPerkPoints", fixture, arguments: [.integer(3)])
        game("AddPerkPoints", fixture, arguments: [.integer(-2)])
        #expect(fixture.levels.perkPoints == 3)
        game("SetPerkPoints", fixture, arguments: [.integer(7)])
        #expect(fixture.levels.perkPoints == 7)
        game("SetPerkPoints", fixture, arguments: [.integer(-1)])
        #expect(fixture.levels.perkPoints == 255)
    }

    /// A session with no character leveling refuses both natives rather than
    /// answering zero, which would read as a player who has spent everything.
    @Test func anUnwiredSessionRefusesBothPerkPointNatives() {
        let fixture = Self.fixture(wired: false)

        #expect(PapyrusWorldFixture.isInvalidArguments(
            game("GetPerkPoints", fixture, returnType: .integer)
        ))
        #expect(PapyrusWorldFixture.isInvalidArguments(
            game("ModPerkPoints", fixture, arguments: [.integer(1)])
        ))
    }
}
