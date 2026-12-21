// Both actors of a kill move have their deaths held back. `KillActor` kills with the partner
// as killer, unless a death was tried during the hold: then the player is the killer. The
// 15 s timer counts only on the ground.

@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import Testing

@MainActor
struct KillMoveHoldTests {
    private static let killer = ReferenceKey.generated(1)
    private static let victim = ReferenceKey.generated(2)

    private static func killMove() -> PairedAnimationPlay {
        PairedAnimationPlay(
            lead: killer, partner: victim, idle: "KillMoveA", event: "pa_KillMoveA", start: 0
        )
    }

    @Test func bothActorsAreHeldAndKillActorKillsWithThePartner() {
        let idles = IdleCoordinator(world: nil, data: nil)
        idles.startKillMoveHolds(Self.killMove())
        #expect(idles.killMoveHolds.keys.sorted() == [Self.killer, Self.victim])
        #expect(idles
            .endKillMoveHold(of: Self.victim, on: "KillActor") == .dies(killer: Self.killer))
        #expect(idles.endKillMoveHold(of: Self.victim, on: "KillActor") == .notHeld)
        #expect(idles.endKillMoveHold(of: Self.killer, on: "KillMoveEnd") == .lives)
    }

    @Test func aDeathTriedDuringTheHoldNamesThePlayer() {
        let idles = IdleCoordinator(world: nil, data: nil)
        idles.startKillMoveHolds(Self.killMove())
        #expect(idles.holdsDeath(of: Self.killer))
        #expect(!idles.holdsDeath(of: .generated(3)))
        #expect(idles.endKillMoveHold(of: Self.killer, on: "KillMoveEnd") == .dies(killer: .player))
        #expect(idles.endKillMoveHold(of: Self.victim, on: "Idle") == .notHeld)
    }

    @Test func aPairThatIsNoKillMoveHoldsNothing() {
        let idles = IdleCoordinator(world: nil, data: nil)
        idles.startKillMoveHolds(PairedAnimationPlay(
            lead: Self.killer, partner: Self.victim, idle: "Hug", event: "pa_HugA", start: 0
        ))
        #expect(idles.killMoveHolds.isEmpty)
    }

    @Test func theRequestFollowsTheEnd() {
        let execution = KillMoveHoldRules.request(
            after: .notHeld, event: "KillActor", unheldKiller: nil
        )
        #expect(execution == KillRequest(killer: nil))
        #expect(KillMoveHoldRules.request(after: .notHeld, event: "Idle", unheldKiller: nil) == nil)
        #expect(KillMoveHoldRules
            .request(after: .lives, event: "KillMoveEnd", unheldKiller: nil) == nil)
        #expect(KillMoveHoldRules.request(
            after: .dies(killer: .player), event: "KillMoveEnd", unheldKiller: nil
        ) == KillRequest(killer: .player))
    }

    @Test func theTimerKillsATriedDeathOnlyOnTheGround() {
        let world = PairedIdleWorld()
        let idles = IdleCoordinator(world: world, data: nil)
        idles.startKillMoveHolds(Self.killMove())
        _ = idles.holdsDeath(of: Self.victim)
        var flying = IdleActorPresence(
            key: Self.victim, feet: .zero, procedure: nil, isDead: false
        )
        flying.isFlying = true
        idles.advanceKillMoveHolds(by: 20, actors: [Self.victim: flying])
        #expect(idles.killMoveHolds[Self.victim] != nil)
        #expect(idles.killMoveHolds[Self.killer] == nil, "the untried killer just lives")
        idles.advanceKillMoveHolds(by: 20, actors: [:])
        #expect(idles.killMoveHolds.isEmpty)
        #expect(world.heldKills == [Self.victim])
    }
}
