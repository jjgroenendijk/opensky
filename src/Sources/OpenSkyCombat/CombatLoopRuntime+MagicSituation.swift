// What the tests of a magic item read of a fighter, its target, and the ground between them
// (docs/skyrim/combat/magic-choice.md#the-test-of-each-kind).

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

private struct ThreateningFoe {
    let key: ReferenceKey
    let feet: SIMD3<Float>
    let yaw: Float
}

extension CombatLoopRuntime {
    struct SituationReads {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
        let actor: CombatActorObservation
        let target: MeleeTarget
        let caster: CombatCaster

        var style: CombatStyleTuning {
            owner.styleTuning(of: actor.key) ?? .neutral
        }

        private var radii: Float {
            actor.capsule.radius * actor.scale + target.capsule.radius
        }

        /// `paidBy` is the hand whose staff pays; its charge counts for a staff.
        func situation(
            paidBy hand: SpellHand?, bestAttack: CombatEquipmentEntry? = nil
        ) -> CombatMagicSituation {
            var now = CombatMagicSituation()
            let key = actor.key
            let machine = owner.machines[key]
            let clock = owner.weaponChoices[key]
            now.target = targetFacts()
            now.distance = simd_distance(actor.feet, target.feet)
            now.radii = radii
            now.unreachable = owner.unreachableDistance(of: key, toward: target.key)
            now.outsideArea = owner.areaSphere(of: key).map {
                max(0, simd_distance($0.centre, target.feet) - $0.radius)
            } ?? 0
            now.unseenSeconds = owner.sightClocks[key]?.unseenSeconds ?? 0
            now.isDetectedByGroup = groupDetects()
            now.flees = machine?.phase == .fleeing
            now.isSearching = machine?.phase == .searching
            now.isDark = now.isSearching && world.combatMagic.isDark(for: key)
            now.healthShare = world.combatHealthFraction(of: key)
            now.bleedsOut = world.combatMagic.isInPlainBleedout(key)
            now.magicka = caster.magicka
            now.magickaShare = caster.magickaMaximum > 0
                ? caster.magicka / caster.magickaMaximum : 0
            now.staffCharge = hand.flatMap { caster.staffCharge[$0] } ?? .infinity
            now.isReanimated = caster.isReanimated
            now.restoreLimits = CombatRestoreLimits(defensive: style.defensiveMultiplier)
            now.pauses = owner.magics[key]?.pauses ?? [:]
            now.secondsSinceThreat = owner.magics[key]?.secondsSinceThreat ?? .infinity
            now.bestAttack = bestAttack ?? clock?.bestAttack
            return now
        }

        // MARK: - The target

        private func targetFacts() -> CombatMagicTarget {
            var facts = CombatMagicTarget()
            let readiness = CombatLoopRuntime.WeaponReadiness(owner: owner)
            facts.range = readiness.targetRange(of: target.key, world: world)
            facts.preferred = owner.weaponChoices[target.key]?.sets?.useNow.best ?? .infinity
            facts.holdsWeapon = world.combatMagic.canBeDisarmed(target.key)
            let casts = world.combatMagic.caster(of: target.key)?.phases.values
                .contains { $0 != .idle } ?? false
            if target.key == world.combatPlayer.key {
                facts.facesCaster = isFaced(by: world.combatPlayer.facing)
                facts.isAttacking = casts || world.combatPlayerMelee()?.phase.isAttacking == true
            } else {
                let phase = owner.machines[target.key]?.phase
                facts.facesCaster = world.combatActor(key: target.key)
                    .map { isFaced(by: $0.yaw) } ?? false
                facts.isAttacking = casts || phase?.isMeleeAttack == true
                facts.isStaggered = phase == .staggered
            }
            return facts
        }

        private func isFaced(by yaw: Float) -> Bool {
            let way = actor.feet - target.feet
            return angle(from: yaw, to: way) <= CombatMagicTest.wardAngle
        }

        private func angle(from yaw: Float, to way: SIMD3<Float>) -> Float {
            let turn = atan2f(way.y, way.x) - yaw
            return abs(atan2f(sinf(turn), cosf(turn)))
        }

        /// A member of the fighter's group detects the target now.
        private func groupDetects() -> Bool {
            let isSeenBy = { (key: ReferenceKey) in
                world.combatAwareness(of: key, toward: target.key).isDetected
            }
            return isSeenBy(actor.key) || owner.targets.contains { other, foe in
                foe == target.key && other != actor.key
                    && owner.machines[other]?.isEngaged == true && isSeenBy(other)
            }
        }

        // MARK: - The aim

        var sees: Bool {
            (owner.sightClocks[actor.key]?.unseenSeconds ?? 0) <= 0
        }

        /// Whether the fighter sees what `item` is aimed at.
        func sees(for item: CombatMagicItem) -> Bool {
            item.corpse.map { world.combatSees($0, from: actor.key, standingAt: actor.feet) }
                ?? sees
        }

        /// A reanimation is aimed at its dead body, any other spell at the combat target.
        private func line(with item: CombatMagicItem) -> CombatFireLine {
            let body = item.corpse.flatMap { world.combatActor(key: $0) }
                .map { MeleeTarget(key: $0.key, feet: $0.feet, capsule: $0.capsule) }
            return CombatLoopRuntime.BehaviorStrikes(owner: owner)
                .fireLine(of: actor, at: body ?? target, weapon: .spell(item.spell))
        }

        func aimPoint(of item: CombatMagicItem) -> SIMD3<Float> {
            world.combatMagic.aimPoint(of: line(with: item))
        }

        func isInRange(_ item: CombatMagicItem) -> Bool {
            guard item.needsAim, let range = item.range else { return true }
            let line = line(with: item)
            let magic = world.combatMagic
            return simd_distance(magic.aimPoint(of: line), magic.launchPoint(of: line))
                < range.maximum + radii
        }

        /// The aim is within `limit` to each side, and the path is clear.
        func aims(
            within limit: Float, with item: CombatMagicItem, releaseSeconds: Float
        ) -> Bool {
            guard
                faces(within: limit, for: item, releaseSeconds: releaseSeconds),
                case .clear = test(item, aimsNormally: false, releaseSeconds: releaseSeconds)
            else { return false }
            return true
        }

        func faces(
            within limit: Float, for item: CombatMagicItem, releaseSeconds: Float
        ) -> Bool {
            var line = line(with: item)
            line.releaseSeconds = releaseSeconds
            return world.combatShotFacing(line).isWithin(limit)
        }

        func test(
            _ item: CombatMagicItem, aimsNormally: Bool, releaseSeconds: Float
        ) -> CombatShotTest {
            var line = line(with: item)
            line.aimsNormally = aimsNormally
            line.variance = NPCArcheryAim.spellAimVariance(concentration: item.isConcentration)
            line.releaseSeconds = releaseSeconds
            return world.testCombatShot(
                line, within: item.range.map { $0.maximum + radii } ?? .infinity
            )
        }

        // MARK: - The threat a ward waits for

        /// How far, and how far to each side, a foe counts.
        private static let threat = (
            distance: Float(4096), side: Float(45) * .pi / 180, swingShare: Float(1.5),
            aimSide: Float(15) * .pi / 180
        )

        var isThreatened: Bool {
            owner.magics[actor.key]?.isShotComing == true || foes().contains(where: isThreat)
        }

        private func foes() -> [ThreateningFoe] {
            var foes = world.combatActors().filter {
                !$0.isDead && owner.targets[$0.key] == actor.key
            }.map { ThreateningFoe(key: $0.key, feet: $0.feet, yaw: $0.yaw) }
            if owner.combatTargets(of: actor.key).contains(world.combatPlayer.key) {
                let player = world.combatPlayer
                foes.append(
                    ThreateningFoe(key: player.key, feet: player.feet, yaw: player.facing)
                )
            }
            return foes
        }

        private func isThreat(_ foe: ThreateningFoe) -> Bool {
            let distance = simd_distance(foe.feet, actor.feet)
            guard
                distance <= Self.threat.distance,
                angle(from: actor.yaw, to: foe.feet - actor.feet) <= Self.threat.side
            else { return false }
            let isPlayer = foe.key == world.combatPlayer.key
            let weapon = world.combatWeapon(of: foe.key)
            let swings = isPlayer
                ? world.combatPlayerMelee()?.phase.isAttacking == true
                : owner.machines[foe.key]?.phase.isMeleeAttack == true
            let aims = angle(from: foe.yaw, to: actor.feet - foe.feet) <= Self.threat.aimSide
            let casts = world.combatMagic.caster(of: foe.key)?.phases.values
                .contains { $0 != .idle } ?? false
            if casts || weapon.handType.isRanged && swings {
                return aims
            }
            let reach = CombatLoopRuntime.WeaponReadiness(owner: owner)
                .targetRange(of: foe.key, world: world) ?? 0
            return swings && distance <= reach * Self.threat.swingShare
        }
    }
}

extension CombatLoopRuntime.SituationReads {
    init(steps: CombatLoopRuntime.FighterMagicSteps, caster: CombatCaster) {
        self.init(
            owner: steps.owner, world: steps.world, actor: steps.actor, target: steps.target,
            caster: caster
        )
    }
}
