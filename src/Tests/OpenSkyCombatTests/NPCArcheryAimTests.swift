// The NPC archer rules from docs/skyrim/combat/archery.md, NPC archers: lead, noise, arc and
// spread, and an archer in the combat loop that shoots instead of closing in.

import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyConditions
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct NPCArcheryAimTests {
    @Test func aStillTargetIsNotLedAndAMovingOneIs() {
        let origin = SIMD3<Float>(0, 0, 0)
        let point = SIMD3<Float>(1000, 0, 0)
        #expect(NPCArcheryAim.lead(from: origin, to: point, velocity: .zero, speed: 2000) == point)
        let led = NPCArcheryAim.lead(
            from: origin, to: point, velocity: SIMD3(0, 100, 0), speed: 2000
        )
        // About half a second of flight: the aim moves about 50 units sideways.
        #expect(abs(led.y - 50) < 2)
        #expect(NPCArcheryAim.lead(
            from: origin, to: SIMD3(9000, 0, 0), velocity: SIMD3(0, 100, 0), speed: 2000
        ) == SIMD3(9000, 0, 0))
    }

    /// A shot at 45 degrees covers the ground at cos 45 of its speed.
    @Test func gravityMakesTheLeadLonger() {
        let speed: Float = 1000
        let gravity: Float = 1000
        let point = SIMD3<Float>(1000, 0, 0)
        let led = NPCArcheryAim.lead(
            from: .zero, to: point, velocity: SIMD3(0, 0.1, 0), speed: speed, gravity: gravity
        )
        #expect(abs(led.y - 0.1 * Float(2).squareRoot()) < 0.005)
    }

    @Test func noiseStaysInsideItsBox() {
        var random = ConditionRandom(seed: 3)
        for _ in 0 ..< 200 {
            let moved = NPCArcheryAim.noisy(.zero, random: &random)
            #expect(all(abs(moved) .<= SIMD3(repeating: 0.9 * 16)))
        }
        #expect(NPCArcheryAim.noisy(.one, random: &random, variance: 0) == .one)
        // The noise also goes up to the variance's share of the way to another body point.
        var highest: Float = 0
        var lowest: Float = 0
        for _ in 0 ..< 500 {
            let moved = NPCArcheryAim.noisy(
                .zero, random: &random, base: 1e-6, drifts: [SIMD3(0, 0, 40), SIMD3(0, 0, -40)]
            )
            highest = max(highest, moved.z)
            lowest = min(lowest, moved.z)
        }
        #expect(highest > 30)
        #expect(highest <= 36.001)
        #expect(lowest < -30)
        #expect(lowest >= -36.001)
    }

    @Test func theSpreadNarrowsWithSkillAndStaysInsideTheCone() {
        #expect(abs(NPCArcheryAim.maximumSpread(skill: 40, coneDegrees: 4) - 2.4 * .pi / 180)
            < 1e-6)
        #expect(NPCArcheryAim.maximumSpread(skill: 100, coneDegrees: 4) == 0)
        #expect(NPCArcheryAim.maximumSpread(skill: -50, coneDegrees: 4) == 4 * .pi / 180)
        var random = ConditionRandom(seed: 9)
        let forward = SIMD3<Float>(0.6, 0.8, 0)
        let maximum = NPCArcheryAim.maximumSpread(skill: 0, coneDegrees: 4)
        for _ in 0 ..< 200 {
            let shot = NPCArcheryAim.spread(forward, maximum: maximum, random: &random)
            #expect(acos(min(1, simd_dot(shot, forward))) <= maximum * 1.5 + 1e-4)
            #expect(abs(simd_length(shot) - 1) < 1e-4)
        }
        #expect(NPCArcheryAim.spread(forward, maximum: 0, random: &random) == forward)
    }

    @Test func theArcRisesToMeetTheDrop() {
        let flat = NPCArcheryAim.ballistic(
            from: .zero, to: SIMD3(1000, 0, 0), speed: 2000, gravity: 0
        )
        #expect(flat == SIMD3(1, 0, 0))
        let arc = NPCArcheryAim.ballistic(
            from: .zero, to: SIMD3(1000, 0, 0), speed: 2000, gravity: 700
        )
        #expect(arc.z > 0)
        #expect(abs(simd_length(arc) - 1) < 1e-5)
        let tooFar = NPCArcheryAim.ballistic(
            from: .zero, to: SIMD3(100_000, 0, 0), speed: 500, gravity: 700
        )
        #expect(abs(asin(tooFar.z) - .pi / 4) < 1e-5)
    }

    @Test func aTrackMeasuresOneStepOfMovement() {
        var track = TargetTrack(feet: .zero, step: 0)
        track.note(SIMD3(10, 0, 0), step: 0.1, seconds: 0.1)
        track.note(SIMD3(99, 0, 0), step: 0.1, seconds: 0.1)
        #expect(track.velocity == SIMD3(100, 0, 0))
    }

    @Test func anArcherShootsFromRangeInsteadOfClosingIn() {
        let (runtime, world) = CombatLoopFixture.session(feet: SIMD3(1000, 0, 0))
        world.weapons[CombatLoopFixture.opponent] = MeleeWeaponProfile(
            damage: 8, reach: 1, handType: .bow
        )
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: CombatLoopFixture.cycleSeconds * 2)

        #expect(!world.arrowShots.isEmpty)
        #expect(world.arrowShots.first?.bow.handType == .bow)
        #expect(world.damage[.player] == nil)
        // The graph draws the bow before each arrow and looses it with the arrow; the
        // reaction punch never plays over the draw.
        let events = world.actorEvents.filter { $0.key == CombatLoopFixture.opponent }.map(\.name)
        let bowEvents = events.filter {
            [ArcheryGraphNames.bowAttackStart, ArcheryGraphNames.attackRelease].contains($0)
        }
        #expect(bowEvents.first == ArcheryGraphNames.bowAttackStart)
        #expect(bowEvents.filter { $0 == ArcheryGraphNames.attackRelease }.count
            == world.arrowShots.count)
        #expect(!world.clips.contains { $0.key == CombatLoopFixture.opponent })
        // A bow fills both hands, so the left hand picks the bow's readied state.
        let hands = world.actorVariables[CombatLoopFixture.opponent]
        #expect(hands?[CombatGraphNames.leftHandType] == CombatHandType.bow.graphValue)
        #expect(hands?[CombatGraphNames.rightHandEquipped] == CombatHandType.bow.graphValue)
        #expect(hands?[CombatGraphNames.leftHandEquipped] == CombatHandType.bow.graphValue)
        #expect(hands?[CombatGraphNames.magicEquipped] == .int(0))
    }

    /// A target never brought into the firing arc keeps the archer at full draw.
    @Test func aShotHeldTooLongKeepsTheDraw() {
        let (runtime, world) = CombatLoopFixture.session()
        let archer = CombatActorObservation(key: CombatLoopFixture.opponent, feet: .zero)
        let behind = MeleeTarget(key: .player, feet: SIMD3(-1000, 0, 0))
        let bow = MeleeWeaponProfile(damage: 8, reach: 1, handType: .bow)
        runtime.archers.firingHolds[archer.key] = RangedFiringHold()
        let drive = CombatLoopRuntime.BehaviorStrikes(owner: runtime)
        let steps = Int(RangedFiringHold.maximumHold / CombatLoopRuntime.fixedStepSeconds) + 2
        for _ in 0 ..< steps {
            drive.holdFire(of: archer, at: behind, bow: bow, world: world)
        }
        #expect(runtime.archers.firingHolds[archer.key] != nil)
        #expect(world.arrowShots.isEmpty)
        #expect(world.actorEvents.isEmpty)
    }

    /// With a running graph the release waits for `bowDrawn`, and the arrow for
    /// `arrowRelease`.
    @Test func aGraphArcherLoosesOnItsGraphsReleaseMark() {
        let (runtime, world) = CombatLoopFixture.session(feet: SIMD3(1000, 0, 0))
        let archer = CombatLoopFixture.opponent
        world.graphActors = [archer]
        world.weapons[archer] = MeleeWeaponProfile(damage: 8, reach: 1, handType: .bow)
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: CombatLoopFixture.cycleSeconds * 2)
        let names = { world.actorEvents.filter { $0.key == archer }.map(\.name) }
        #expect(names().contains(ArcheryGraphNames.bowAttackStart))
        #expect(!names().contains(ArcheryGraphNames.attackRelease))
        #expect(world.arrowShots.isEmpty)

        runtime.hearGraphEvent(ArcheryGraphNames.bowDrawn, from: archer)
        CombatLoopFixture.run(runtime, seconds: 1)
        #expect(names().contains(ArcheryGraphNames.attackRelease))
        #expect(world.arrowShots.isEmpty)

        runtime.hearGraphEvent(ArcheryGraphNames.arrowRelease, from: archer)
        #expect(world.arrowShots.count == 1)
        runtime.hearGraphEvent(ArcheryGraphNames.arrowRelease, from: archer)
        #expect(world.arrowShots.count == 1)
    }

    @Test func aCrossbowArcherRaisesTheCrossbowDraw() {
        let (runtime, world) = CombatLoopFixture.session(feet: SIMD3(1000, 0, 0))
        world.weapons[CombatLoopFixture.opponent] = MeleeWeaponProfile(
            damage: 8, reach: 1, handType: .crossbow
        )
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: CombatLoopFixture.cycleSeconds * 2)
        let events = world.actorEvents.filter { $0.key == CombatLoopFixture.opponent }.map(\.name)
        #expect(events.contains(ArcheryGraphNames.crossbowAttackStart))
        #expect(!events.contains(ArcheryGraphNames.bowAttackStart))
    }

    @Test func aProjectileWithoutAimCorrectionFliesStraightAtTheTarget() {
        let origin = SIMD3<Float>(0, 0, 100)
        let centre = SIMD3<Float>(1000, 0, 100)
        let moving = SIMD3<Float>(0, 300, 0)
        var record = Projectile(
            formID: FormID(0x10), flags: [.disableCombatAimCorrection], gravityFactor: 0.35,
            speed: 3000, range: 0, modelPath: nil
        )
        var random = ConditionRandom(seed: 5)
        let straight = CombatLoopWorldPart.ArcheryShots.launch(
            (origin, centre), velocity: moving,
            profile: ProjectileProfile(record: record), random: &random
        )
        #expect(straight == SIMD3(1, 0, 0))
        record = Projectile(
            formID: FormID(0x10), flags: [], gravityFactor: 0.35, speed: 3000, range: 0,
            modelPath: nil
        )
        let corrected = CombatLoopWorldPart.ArcheryShots.launch(
            (origin, centre), velocity: moving,
            profile: ProjectileProfile(record: record), random: &random
        )
        #expect(corrected.y > 0.05)
        #expect(corrected.z > 0)
    }

    @Test func aLobberAimsForFullWorldGravity() {
        var profile = ProjectileProfile(
            speed: 1000, gravityFactor: 0.2, range: 0, collisionRadius: 1
        )
        #expect(profile.effectiveGravityFactor == 0.2)
        profile.kind = .lobber
        #expect(profile.effectiveGravityFactor == 1)
    }

    /// A spell area of 10 feet is 220 units, past `fCombatAimProjectileGroundMinRadius`.
    @Test func aLargeBlastIsAimedAtTheFeet() {
        var settings = ArcherySettings.resolve(store: GameSettingStore(plugins: []))
        #expect(settings.groundAimMinimumRadius == 128)
        #expect(settings.aimsLow(explosionRadius: 0, spellArea: 10))
        #expect(settings.aimsLow(explosionRadius: 200, spellArea: 0))
        #expect(!settings.aimsLow(explosionRadius: 128, spellArea: 5))
        #expect(!settings.aimsLow(explosionRadius: .nan, spellArea: 0))
        settings.groundAimMinimumRadius = 300
        #expect(!settings.aimsLow(explosionRadius: 200, spellArea: 10))
    }
}
