// What a change of footing performs, and the plain events of a session with no idle records.

import OpenSkyWorldInterface
import Testing

struct ActorFootingTests {
    private static let air = ActorFooting(isInAir: true, verticalVelocity: -10)

    @Test func onlyAStepThatStartsInTheAirFallsOrLands() {
        #expect(Self.air.groundAction(after: ActorFooting()) == nil)
        #expect(Self.air.groundAction(after: Self.air) == .fall)
        #expect(ActorFooting().groundAction(after: Self.air) == .land)
        #expect(ActorFooting(isSwimming: true).groundAction(after: Self.air) == .land)
        let rising = ActorFooting(isInAir: true, verticalVelocity: 50)
        #expect(rising.groundAction(after: Self.air) == nil)
    }

    @Test func aSaveKeepsTheFooting() {
        for footing in [
            ActorFooting(),
            ActorFooting(isSwimming: true),
            ActorFooting(isInAir: true)
        ] {
            #expect(ActorFooting(footing.saved) == footing)
        }
    }

    @Test func theStateBeforeTheActionPicksTheSneakEvent() {
        #expect(LocomotionActionFacts().plainEvent(for: .sneak) == "SneakStart")
        #expect(LocomotionActionFacts(isSneaking: true).plainEvent(for: .sneak) == "SneakStop")
        let swimming = LocomotionActionFacts(isSwimming: true)
        #expect(swimming.plainEvent(for: .swimStateChange) == "SwimStart")
        #expect(swimming.plainEvent(for: .waterWalkStart) == nil)
    }
}
