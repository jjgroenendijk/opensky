// The record a combat group keeps of one target. See
// docs/skyrim/ai/detection.md#keeping-a-combat-target.

@testable import OpenSkyPerceptionInterface
import simd
import Testing

struct CombatTargetTrackTests {
    private let origin = SIMD3<Float>(0, 0, 0)

    private func seen(at position: SIMD3<Float>) -> CombatTargetSighting {
        CombatTargetSighting(value: 30, counts: true, position: position)
    }

    private func unseen(at position: SIMD3<Float>, value: Float = 0) -> CombatTargetSighting {
        CombatTargetSighting(value: value, counts: false, position: position)
    }

    /// A noticed track, `seconds` after the sighting, with the target at `position`.
    private func noticed(
        then position: SIMD3<Float>, for seconds: Int
    ) -> CombatTargetTrack {
        var track = CombatTargetTrack()
        track.advance(seen(at: origin), by: 1)
        for _ in 0 ..< seconds {
            track.advance(unseen(at: position), by: 1)
        }
        return track
    }

    @Test func theLastKnownPositionFollowsTheTargetForTenSeconds() {
        let near = SIMD3<Float>(700, 0, 0)
        #expect(noticed(then: near, for: 9).lastKnown == near)
        var track = noticed(then: near, for: 9)
        track.advance(unseen(at: SIMD3(760, 0, 0)), by: 1)
        #expect(track.lastKnown == near)
        #expect(track.phase == .noticed)
    }

    @Test func aTargetThatRunsFarIsNoLongerFollowed() {
        let track = noticed(then: SIMD3(800, 0, 0), for: 3)
        #expect(track.lastKnown == origin)
        #expect(track.phase == .noticed)
    }

    @Test func aStandingTargetIsLostAfterTwentySeconds() {
        #expect(noticed(then: origin, for: 18).phase == .noticed)
        #expect(noticed(then: origin, for: 19).phase == .lost)
        // A target that left the follow range is lost 10 s after it left.
        #expect(noticed(then: SIMD3(800, 0, 0), for: 10).phase == .lost)
    }

    @Test func aMemberThatLooksAtAnInvisibleTargetLosesIt() {
        var track = noticed(then: origin, for: 1)
        var sighting = unseen(at: origin, value: -5)
        sighting.memberSeesTarget = true
        track.advance(sighting, by: 1)
        #expect(track.phase == .noticed)
        sighting.isInvisible = true
        track.advance(sighting, by: 1)
        #expect(track.phase == .lost)
    }

    @Test func aTargetThatHitAMemberUnseenIsLostWithAPlaceToSearch() {
        var track = CombatTargetTrack()
        let sighting = unseen(at: origin, value: -5)
        track.advance(sighting, by: 1)
        #expect(track.phase == .hidden)
        track.addSearchPlace(SIMD3(100, 0, 0))
        #expect(track.isListed)
        #expect(track.heard?.position == SIMD3(100, 0, 0))
        #expect(track.lastKnown == nil)
        track.advance(sighting, by: 1)
        #expect(track.phase == .lost)
    }

    @Test func aPositiveValueThatDoesNotCountLosesTheTarget() {
        var track = CombatTargetTrack()
        track.advance(unseen(at: origin, value: 3), by: 1)
        #expect(track.phase == .lost)
        #expect(track.isListed)
        track.advance(seen(at: origin), by: 1)
        #expect(track.phase == .noticed)
    }

    @Test func aLostTargetCountsItsTimeUntilItIsNoticedAgain() {
        var track = CombatTargetTrack()
        track.advance(unseen(at: origin, value: 3), by: 1)
        track.advance(unseen(at: origin), by: 28)
        #expect(track.phase == .lost)
        #expect(track.lostSeconds == 29)
        track.advance(seen(at: origin), by: 1)
        #expect(track.lostSeconds == 0)
    }

    @Test func aMergeKeepsTheLaterPlaceAndTakesTheOtherState() {
        var older = noticed(then: origin, for: 19)
        var newer = CombatTargetTrack()
        newer.notice(at: SIMD3(50, 0, 0))
        older.merge(newer)
        #expect(older.phase == .noticed)
        #expect(older.lastKnown == SIMD3(50, 0, 0))
        newer.merge(noticed(then: origin, for: 19))
        #expect(newer.phase == .lost)
        #expect(newer.lastKnown == SIMD3(50, 0, 0))
    }

    @Test func aNoticedTargetKeepsItsPlaceOverASearchPlace() {
        var track = noticed(then: origin, for: 1)
        track.addSearchPlace(SIMD3(500, 0, 0))
        #expect(track.lastKnown == origin)
        var none = CombatTargetTrack()
        none.advance(unseen(at: origin), by: .nan)
        #expect(none == CombatTargetTrack())
    }
}
