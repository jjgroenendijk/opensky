// The perk sky's pure parts: where stars and lines go and which state each shows,
// how the camera turns and moves in, and which sequence each star plays.

import Foundation
@testable import OpenSkyMenus
import OpenSkyProgressionInterface
import simd
import Testing

@MainActor
struct PerkSkyTests {
    private static func perk(
        _ node: UInt32, x: Float, y: Float, to connections: [UInt32] = [], owned: Bool = false
    ) -> SkillsMenuPerk {
        SkillsMenuPerk(
            node: node, name: "Perk \(node)", description: "", requirement: "", gridX: x,
            gridY: y, column: Int(x), connections: connections, ownedRank: owned ? 1 : 0,
            rankCount: 1,
            refusal: nil
        )
    }

    private static func close(_ lhs: SIMD3<Float>, _ rhs: SIMD3<Float>) -> Bool {
        simd_distance(lhs, rhs) < 0.001
    }

    @Test func slotsTurnClockwiseFromPointZero() {
        #expect(Self.close(PerkSkyLayout.defaultAnchor(slot: 0), [0, 99.34, 0]))
        let right = PerkSkyLayout.defaultAnchor(slot: 1)
        #expect(right.x > 33 && right.x < 35, "slot 1 is 20 degrees to the right")
        #expect(PerkSkyLayout.anchorName(slot: 7) == "Point07")
    }

    @Test func aTreeGrowsOutwardAndUpFromItsAnchor() {
        let stars = PerkSkyLayout.stars(
            [
                Self.perk(1, x: 2, y: 0, to: [2], owned: true),
                Self.perk(2, x: 3, y: 1, to: [3]),
                Self.perk(3, x: 1, y: 2)
            ],
            at: (0, [0, 99.34, -0.07]), selected: nil, settings: PerkSkySettings()
        )
        #expect(Self.close(stars[0].position, [-2.5, 99.34, 4.93]), "half of column 3 is ahead")
        #expect(Self.close(stars[1].position, [-7.5, 114.34, 13.93]))
        #expect(stars.map(\.state) == [.owned, .unlocked, .locked])
    }

    @Test func aStarsOffsetMovesItButNotTheTreesCentre() {
        let perk = SkillsMenuPerk(
            node: 1, name: "", description: "", requirement: "", gridX: 2.78, gridY: 1.2,
            column: 3, connections: [], ownedRank: 0, rankCount: 1, refusal: nil
        )
        #expect(PerkSkyLayout.highestColumn([perk]) == 3)
        let place = PerkSkyLayout.position(
            perk, highestColumn: 3, at: (0, [0, 99.34, -0.07]), settings: PerkSkySettings()
        )
        #expect(Self.close(place, [-6.4, 117.34, 15.73]))
        let right = PerkSkyLayout.position(
            Self.perk(2, x: 0, y: 1), highestColumn: 0, at: (9, .zero), settings: PerkSkySettings()
        )
        #expect(Self.close(right, [0, -15, 14]), "slot 9 faces the other way")
    }

    @Test func aBoxWithoutAParentIsReachableAndTheSelectionWins() {
        let stars = PerkSkyLayout.stars(
            [Self.perk(4, x: 2, y: 0), Self.perk(5, x: 2, y: 1, owned: true)],
            at: (3, .zero), selected: 5, settings: PerkSkySettings()
        )
        #expect(stars.map(\.state) == [.unlocked, .selected])
    }

    @Test func aLineLightsOnceItsLowerPerkIsOwned() {
        let perks = [
            Self.perk(1, x: 2, y: 0, to: [2], owned: true), Self.perk(2, x: 2, y: 1, to: [3]),
            Self.perk(3, x: 2, y: 2)
        ]
        let stars = PerkSkyLayout.stars(
            perks, at: (0, .zero), selected: nil, settings: PerkSkySettings()
        )
        let lines = PerkSkyLayout.lines(perks, stars: stars)
        #expect(lines.map(\.state) == [.unlocked, .locked])
        #expect(lines.first.map { Self.close($0.to, stars[1].position) } == true)
    }

    @Test func settingsReadTheLoadOrderAndKeepTheRest() {
        let values: [String: Float] = [
            "fStatsCameraFOV": 60, "fStatsStarLookAtX": 1, "fStatsStarLookAtY": 2,
            "fStatsStarLookAtZ": 3, "fStatsSkillsLookAtX": 9
        ]
        let settings = PerkSkySettings { values[$0] }
        #expect(settings.cameraFOV == 60)
        #expect(settings.starLookAt == [1, 2, 3])
        #expect(
            settings.skillsLookAt == PerkSkySettings().skillsLookAt,
            "one axis alone is ignored"
        )
    }

    /// The turn after a key held for `held` seconds, at 60 frames a second: when the
    /// selection first changed, when the turn ended, and where.
    private static func tap(
        _ held: Double
    ) -> (changed: Double, turn: (ended: Double, degrees: Float)) {
        let settings = PerkSkySettings()
        var turn = PerkSkyTurn()
        turn.update(now: 0, settings: settings)
        turn.hold(1)
        var changed = 0.0
        for frame in 1 ... 300 {
            let now = Double(frame) / 60
            if now > held + 0.001 {
                turn.release(1)
            }
            turn.update(now: now, settings: settings)
            if changed == 0, turn.nearestSlot(of: 18) == 1 {
                changed = now
            }
            if turn.held == 0, turn.speed == 0 {
                return (changed, (now, turn.degrees))
            }
        }
        return (changed, (.infinity, turn.degrees))
    }

    @Test func aTapRunsOutJustBeforeTheNextSlot() {
        for (held, changes) in [(0.1, 0.30), (0.3, 0.40), (0.5, 0.52)] {
            let (changed, turn) = Self.tap(held)
            #expect(abs(changed - changes) < 0.06, "held \(held) s")
            #expect(turn.ended > 1, "held \(held) s")
            #expect(turn.ended < 1.35, "held \(held) s")
            #expect(turn.degrees < 20)
            #expect(turn.degrees > 19.8, "it stops about 0.1 degrees short, with no snap")
        }
    }

    @Test func aLongHoldPassesAnchorsAndStopsAtTheThird() {
        let (_, turn) = Self.tap(1)
        #expect(abs(turn.ended - 1.9) < 0.15)
        #expect(abs(turn.degrees - 60) < 0.2)
    }

    @Test func theOtherDirectionStartsFromThePresentSpeed() {
        let settings = PerkSkySettings()
        var turn = PerkSkyTurn()
        turn.update(now: 0, settings: settings)
        turn.hold(1)
        for frame in 1 ... 120 {
            turn.update(now: Double(frame) / 60, settings: settings)
        }
        #expect(abs(turn.speed - 2) < 0.001)
        turn.hold(-1)
        turn.release(1)
        for frame in 121 ... 160 {
            turn.update(now: Double(frame) / 60, settings: settings)
        }
        #expect(abs(turn.speed) < 0.06, "it stands still after about 0.67 s")
        for frame in 161 ... 240 {
            turn.update(now: Double(frame) / 60, settings: settings)
        }
        #expect(abs(turn.speed + 2) < 0.001)
    }

    @Test func aPressBetweenTwoFramesStillTurnsTheRing() {
        let settings = PerkSkySettings()
        var turn = PerkSkyTurn()
        turn.update(now: 0, settings: settings)
        turn.hold(-1)
        turn.release(-1)
        for frame in 1 ... 180 {
            turn.update(now: Double(frame) / 60, settings: settings)
        }
        #expect(turn.nearestSlot(of: 18) == 17)
        #expect(turn.speed == 0)
        turn.settle(on: 17)
        #expect(abs(turn.degrees - 340) < 0.01)
    }

    @Test func aSlowFrameStopsAtTheAnchor() {
        let settings = PerkSkySettings()
        var turn = PerkSkyTurn()
        turn.update(now: 0, settings: settings)
        turn.hold(1)
        turn.update(now: 0.25, settings: settings)
        turn.release(1)
        for frame in 2 ... 40 {
            turn.update(now: Double(frame) / 4, settings: settings)
        }
        #expect(turn.speed == 0)
        #expect(abs(turn.degrees - 20) < 0.2)
    }

    @Test func theCameraStandsAtTheCentreAndBeforeTheStar() {
        let settings = PerkSkySettings()
        let ring = PerkSkyLayout.ringCamera(
            eye: .zero, anchor: [0, 100, 0], ahead: 90, settings: settings
        )
        #expect(ring.eye == .zero)
        #expect(Self.close(ring.target, [100, 0, 5]))
        let front = PerkSkyLayout.starCamera([-2.5, 99.34, 4.93], slot: 0, settings: settings)
        #expect(Self.close(front.eye, [-2.5, 91.34, 4.93]))
        #expect(Self.close(front.target, [-2.5, 99.34, 5.93]))
        let back = PerkSkyLayout.starCamera([0, -100, 0], slot: 9, settings: settings)
        #expect(Self.close(back.eye, [0, -92, 0]), "the offset turns with the tree")
    }

    @Test func theCameraMovesInAndBackInOneSecondEach() {
        let ring = PerkSkyCamera(eye: .zero, target: [0, 100, 0])
        let star = PerkSkyCamera(eye: [0, 90, 0], target: [0, 100, 10])
        let next = PerkSkyCamera(eye: [0, 90, 20], target: [0, 100, 20])
        var motion = PerkSkyMotion()
        #expect(motion.camera(now: 0, ring: ring, star: nil) == ring)
        #expect(motion.camera(now: 1, ring: ring, star: (7, star)) == ring)
        let quarter = motion.camera(now: 1.25, ring: ring, star: (7, star))
        #expect(abs(quarter.eye.y - 90 * (1 - cos(.pi / 4)) / 2) < 0.001)
        #expect(motion.isMoving)
        #expect(motion.camera(now: 2, ring: ring, star: (7, star)) == star)
        #expect(!motion.isMoving)
        _ = motion.camera(now: 3, ring: ring, star: (8, next))
        let half = motion.camera(now: 3.5, ring: ring, star: (8, next))
        #expect(Self.close(half.eye, [0, 90, 10]))
        #expect(motion.camera(now: 4, ring: ring, star: (8, next)) == next)
        _ = motion.camera(now: 5, ring: ring, star: nil)
        let back = motion.camera(now: 5.5, ring: ring, star: nil)
        #expect(abs(back.eye.y - 90 * (1 - sin(.pi / 4))) < 0.001)
        #expect(motion.star == nil)
        #expect(motion.camera(now: 6, ring: ring, star: nil) == ring)
    }

    @Test func aStarPlaysItsTransitionThenSettles() {
        var animator = PerkSkyAnimator<Int>()
        let duration: (String) -> Float? = { $0 == "Own" ? Float(0.5) : Float(3) }
        let transition: (String) -> String? = {
            PerkStarState(rawValue: $0)?.transition(to: .owned)
        }
        let first = animator.playback(
            1, state: "Unlocked", transition: { _ in nil }, at: (0, duration)
        )
        #expect(first.sequence == "Unlocked")
        let buy = animator.playback(
            1, state: "Owned", transition: transition, at: (1, duration)
        )
        #expect(buy.sequence == "Own")
        #expect(buy.next == "Owned")
        let held = animator.playback(
            1, state: "Owned", transition: transition, at: (1.2, duration)
        )
        #expect(held.sequence == "Own")
        let settled = animator.playback(
            1, state: "Owned", transition: transition, at: (1.6, duration)
        )
        #expect(settled.sequence == "Owned")
        #expect(PerkStarState.selected.transition(to: .owned) == "Deselect")
        #expect(PerkLineState.locked.transition(to: .unlocked) == "Unlock")
    }

    @Test func aLineStretchesFromItsLowerStarToItsUpperStar() {
        let basis = SkillsMenuCoordinator.PerkSkyState.lineBasis(
            from: [1, 2, 3], to: [1, 2, 13], meshLength: 5, width: 0.5
        )
        let end = basis * SIMD4<Float>(0, 5, 0, 1)
        #expect(Self.close(SIMD3(end.x, end.y, end.z), [1, 2, 13]))
        #expect(abs(
            simd_length(SIMD3(basis.columns.0.x, basis.columns.0.y, basis.columns.0.z))
                - 0.5
        ) < 0.001)
    }
}
