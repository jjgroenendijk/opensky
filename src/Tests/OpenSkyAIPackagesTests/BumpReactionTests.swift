// A bumped NPC speaks, plays its bump idle, and steps away from the player, then holds
// before its package resumes (docs/skyrim/combat/bump-reactions.md).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct BumpReactionTests {
    private let farmer = ReferenceKey.plugin(name: "test.esm", objectID: 0x100)

    private func contact(isBig: Bool = false) -> BumpContact {
        var contact = BumpContact(
            actor: farmer, actorFeet: SIMD3(100, 0, 0), playerFeet: SIMD3(60, 0, 0)
        )
        contact.isBig = isBig
        contact.direction = 90
        return contact
    }

    private func reaction(isSmall: Bool) -> [BumpCommand] {
        [
            .speak(farmer), .react(farmer, direction: 90, isSmall: isSmall),
            .move(farmer, to: SIMD3(225, 0, 0))
        ]
    }

    @Test func aSmallBumpReactsAfterItsDelayThenHolds() {
        var bumps = BumpReactions()
        let settings = BumpReactionSettings.vanilla
        #expect(bumps.note([contact()], now: 0, settings: settings).isEmpty)
        #expect(bumps.note([contact()], now: 0.9, settings: settings).isEmpty)
        #expect(bumps.reactingActors.isEmpty)
        #expect(bumps.note([contact()], now: 1, settings: settings) == reaction(isSmall: true))
        #expect(bumps.note([contact()], now: 1.5, settings: settings).isEmpty)
        #expect(bumps.reactingActors == [farmer])
        #expect(bumps.advance(now: 3.9).isEmpty)
        #expect(bumps.advance(now: 4) == [farmer])
        #expect(bumps.reactingActors.isEmpty)
        #expect(bumps.reactionCount == 1)
    }

    @Test func aTouchThatEndsEarlyIsForgotten() {
        var bumps = BumpReactions()
        _ = bumps.note([contact()], now: 0, settings: .vanilla)
        _ = bumps.note([], now: 0.5, settings: .vanilla)
        #expect(bumps.note([contact()], now: 1, settings: .vanilla).isEmpty)
        #expect(bumps.reactionCount == 0)
    }

    @Test func aBigBumpReactsAtOnce() {
        var bumps = BumpReactions()
        let commands = bumps.note([contact(isBig: true)], now: 0, settings: .vanilla)
        #expect(commands == reaction(isSmall: false))
    }

    @Test func theMoveIsNeverShorterThanTheMinimum() {
        var settings = BumpReactionSettings.vanilla
        settings.idealMoveDistance = 20
        #expect(settings.moveDistance == 75)
        settings.minMoveDistance = .nan
        settings.idealMoveDistance = -5
        #expect(settings.moveDistance == 0)
    }

    @Test func aPlayerOnTheActorStillGivesADirection() {
        let still = BumpContact(actor: farmer, actorFeet: .zero, playerFeet: .zero)
        #expect(BumpReactions.goal(of: still, distance: 10) == SIMD3(10, 0, 0))
    }

    @Test func cancelDropsTheReaction() {
        var bumps = BumpReactions()
        _ = bumps.note([contact(isBig: true)], now: 0, settings: .vanilla)
        bumps.cancel(farmer)
        #expect(bumps.reactingActors.isEmpty)
        #expect(bumps.advance(now: 5).isEmpty)
    }
}

struct FollowSettingsTests {
    @Test func aGoalNearAFellowFollowerMovesToTheSpacing() {
        let goal = FollowSettings.spacedGoal(
            SIMD3(50, 0, 10), fellows: [SIMD3(0, 0, 0)], spacing: 192
        )
        #expect(goal == SIMD3(192, 0, 10))
        let far = SIMD3<Float>(500, 0, 0)
        #expect(FollowSettings.spacedGoal(far, fellows: [.zero], spacing: 192) == far)
        #expect(FollowSettings.spacedGoal(far, fellows: [far], spacing: 0) == far)
    }

    @Test func aRunningFollowerSlowsNearItsGoalDownToTheFloor() {
        let settings = FollowSettings.vanilla
        #expect(settings.runSpeedScale(remaining: 400, slowingDistance: 200) == 1)
        #expect(settings.runSpeedScale(remaining: 160, slowingDistance: 200) == 0.8)
        #expect(settings.runSpeedScale(remaining: 10, slowingDistance: 200) == 0.75)
        #expect(settings.runSpeedScale(remaining: 10, slowingDistance: 0) == 1)
    }
}
