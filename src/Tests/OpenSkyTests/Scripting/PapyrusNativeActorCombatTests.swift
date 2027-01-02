// The `Actor` combat natives and the `IsInCombat` reading they change, over
// the same synthetic actor as `PapyrusNativeActorTests` plus a real combat
// loop. A separate file only because of the lint type cap.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import simd
import Testing

@MainActor
extension PapyrusNativeActorTests {
    /// `KillSilent` takes the same death path, flagged so the host skips the story
    /// event; `Resurrect` clears the latch and refills health.
    @Test func killSilentFlagsTheDeathAndResurrectUndoesIt() throws {
        let fixture = try Self.fixture()
        call("KillSilent", fixture, receiver: fixture.receiver)
        #expect(fixture.ragdollWorld.manners == [.silent])
        #expect(call(
            "IsDead", fixture, receiver: fixture.receiver, returnType: .boolean
        ) == .returned(.boolean(true)))

        call("Resurrect", fixture, receiver: fixture.receiver)
        #expect(call(
            "IsDead", fixture, receiver: fixture.receiver, returnType: .boolean
        ) == .returned(.boolean(false)))
        #expect(call(
            "GetActorValue", fixture, receiver: fixture.receiver,
            arguments: [.string("Health")], returnType: .float
        ) == .returned(.float(Self.fullHealth)))
    }

    /// `Reset` heals Health in full, and leaves the damage to the other values.
    @Test func resetRevivesAndHealsOnlyHealth() throws {
        let fixture = try Self.fixture()
        call("Kill", fixture, receiver: fixture.receiver)
        call(
            "DamageActorValue", fixture, receiver: fixture.receiver,
            arguments: [.string("Magicka"), .float(30)]
        )
        fixture.session.bridge.actorValues.resetActor(fixture.key, to: nil)
        #expect(!fixture.ragdoll.isDead(fixture.key))
        let expected = [("Health", Self.fullHealth), ("Magicka", Self.fullHealth - 30)]
        for (name, value) in expected {
            #expect(call(
                "GetActorValue", fixture, receiver: fixture.receiver,
                arguments: [.string(name)], returnType: .float
            ) == .returned(.float(value)))
        }
    }

    /// `IsInCombat` reads what the actor is *doing*, not what it feels: an
    /// actor made hostile without a fight running answers false, and only
    /// `StartCombat` (or perceiving the player) turns it true.
    @Test func isInCombatReadsTheFightAndNotACorpse() throws {
        let fixture = try Self.fixture()
        #expect(call(
            "IsInCombat", fixture, receiver: fixture.receiver, returnType: .boolean
        ) == .returned(.boolean(false)))

        fixture.combat.startCombat(fixture.key, with: .player)
        fixture.combat.advance(by: CombatLoopRuntime.fixedStepSeconds * 2)
        #expect(call(
            "IsInCombat", fixture, receiver: fixture.receiver, returnType: .boolean
        ) == .returned(.boolean(true)))

        call("Kill", fixture, receiver: fixture.receiver)
        fixture.combatWorld.kill(fixture.key)
        fixture.combat.advance(by: CombatLoopRuntime.fixedStepSeconds * 2)
        #expect(call(
            "IsInCombat", fixture, receiver: fixture.receiver, returnType: .boolean
        ) == .returned(.boolean(false)))
    }

    /// The call makes no enemy of the player: the fight is all that it starts.
    @Test func startCombatEngagesTheActorWithoutChangingItsHostility() throws {
        let fixture = try Self.fixture()
        let player = fixture.session.world.objectHandle(for: .player)

        call("StartCombat", fixture, receiver: fixture.receiver, arguments: [.object(player)])
        fixture.combat.advance(by: CombatLoopRuntime.fixedStepSeconds * 2)

        #expect(fixture.combatWorld.hostility[fixture.key] == nil)
        #expect(fixture.combat.state.isPlayerInCombat)
    }

    private static func refusal(_ outcome: PapyrusNativeResult) -> String? {
        guard case let .failed(.objectError(_, detail)) = outcome else { return nil }
        return detail
    }

    /// An actor that is sent against itself does nothing, and the script log says nothing.
    @Test func startCombatAgainstItselfIsSilent() throws {
        let fixture = try Self.fixture()
        let own = fixture.session.world.objectHandle(for: fixture.key)
        #expect(call(
            "StartCombat", fixture, receiver: fixture.receiver, arguments: [.object(own)]
        ) == .returned(.none))
        #expect(!fixture.combat.state.isPlayerInCombat)
    }

    @Test func startCombatLogsTheGamesRefusals() throws {
        let fixture = try Self.fixture()
        let player = fixture.session.world.objectHandle(for: .player)
        #expect(Self.refusal(call(
            "StartCombat", fixture, receiver: fixture.receiver, arguments: [.none]
        )) == "Cannot start combat with a None actor")
        #expect(Self.refusal(call(
            "StartCombat", fixture, receiver: player, arguments: [.object(fixture.receiver)]
        )) == "Actor is the player, cannot start combat")
        call("Kill", fixture, receiver: fixture.receiver)
        #expect(Self.refusal(call(
            "StartCombat", fixture, receiver: fixture.receiver, arguments: [.object(player)]
        )) == "Actor is dead, cannot start combat")
    }

    /// `StopCombat` forgets the crimes the actor saw, and `StopCombatAlarm` does not.
    @Test func onlyStopCombatForgetsTheSeenCrimes() throws {
        let fixture = try Self.fixture()
        var forgot: [ReferenceKey] = []
        fixture.session.bridge.natives.actor.forgetSeenCrimes = { forgot.append($0) }
        call("StopCombatAlarm", fixture, receiver: fixture.receiver)
        #expect(forgot.isEmpty)
        call("StopCombat", fixture, receiver: fixture.receiver)
        #expect(forgot == [fixture.key])
    }

    /// `StopCombat` ends the fight and leaves the actor's stored hostility
    /// alone: the wiki's `StopCombat` stops the fighting, not the feeling.
    @Test func stopCombatEndsTheFightAndLeavesHostilityAlone() throws {
        let fixture = try Self.fixture()
        fixture.combat.setHostility(.hostile, on: fixture.key)
        fixture.combat.startCombat(fixture.key, with: .player)
        fixture.combat.advance(by: CombatLoopRuntime.fixedStepSeconds * 2)

        call("StopCombat", fixture, receiver: fixture.receiver)

        // Read before the next step, deliberately. `StopCombat` stops the
        // fighting and leaves the actor hostile and standing in front of the
        // player, so the very next step perceives them and starts it again —
        // the same reason a vanilla script that means it also changes the
        // relationship. Stated in docs/skyrim/combat/loop.md.
        #expect(fixture.combat.phase(of: fixture.key)?.isEngaged != true)
        #expect(fixture.combatWorld.hostility[fixture.key] == .hostile)
        #expect(fixture.combatWorld.packageResumes.contains(fixture.key))
    }

    /// A trap hit on an actor takes the damage off Health, also when a script named
    /// the player as the trap's cause.
    @Test func aTrapHitOnAnActorTakesTheDamage() throws {
        let fixture = try Self.fixture()
        fixture.session.bridge.causeTracking.setActorCause(.player, on: fixture.key)
        let hit = fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "ObjectReference", "ProcessTrapHit", receiver: fixture.receiver,
            arguments: [.object(fixture.receiver), .float(10)]
        ))
        #expect(hit == .returned(.none))
        #expect(call(
            "GetActorValue", fixture, receiver: fixture.receiver,
            arguments: [.string("Health")], returnType: .float
        ) == .returned(.float(Self.fullHealth - 10)))
    }
}
