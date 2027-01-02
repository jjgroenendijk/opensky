// The voice and the potions of an NPC fighter, and what a use leaves behind
// (docs/skyrim/combat/npc-shouts.md, docs/skyrim/combat/npc-casting.md).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopRuntime.FighterMagicSteps {
    // MARK: - Voice and potions

    func stepShout(_ caster: CombatCaster, now: CombatLoopRuntime.SituationReads) {
        guard let chosen = owner.magics[key]?.shout, var loop = owner.magics[key]?.shoutLoop
        else { return }
        guard loop.isShouting || loop.wait <= CombatLoopRuntime.fixedStepSeconds else {
            loop.pass(CombatLoopRuntime.fixedStepSeconds)
            owner.magics[key]?.shoutLoop = loop
            return
        }
        let item = magic.refreshed(chosen, of: key, against: target.key)
        var read = CombatShoutInputs(item: item)
        let situation = now.situation(paidBy: nil)
        let voice = caster.voice
        read.isReady = voice.isReady && voice.recovery <= 0
        read.passes = CombatMagicTest.mayCast(item, in: situation)
        read.isInRange = now.isInRange(item)
        read.isInSight = now.sees
        read.isHandCasting = owner.magics[key]?.isHandCasting == true
        read.isShouting = voice.isCasting
        read.isFlying = inputs.flies && ![.ground, .perch].contains(
            owner.machines[key]?.machine.flight.stage ?? .ground
        )
        read.offensive = now.style.offensiveMultiplier
        let aim = magic.shoutAim(of: key, with: item.spell)
        let release = aim.releaseSeconds
        owner.magics[key]?.shoutReleaseSeconds = release
        let angle = CombatShoutLoop.aimAngle(
            alignsWithNode: aim.alignsWithNode, tracksHead: aim.tracksHead,
            headingMaximum: aim.headingMaximum,
            speed: simd_length(inputs.actorVelocity)
        )
        let starts = loop.step(
            by: CombatLoopRuntime.fixedStepSeconds, read,
            aims: { now.aims(within: angle, with: item, releaseSeconds: release) },
            roll: { owner.unitRoll() }
        )
        if starts, magic.shout(item.spell, by: key) {
            loop.began()
            noteUse(of: item, in: .voice, now: now)
        }
        owner.magics[key]?.shoutLoop = loop
        if loop.isShouting, item.needsAim, now.sees {
            world.turnCombatActor(key, toward: now.aimPoint(of: item))
        }
    }

    func stepPotion(_ now: CombatLoopRuntime.SituationReads) {
        guard
            owner.magics[key]?.potion != nil,
            owner.magics[key]?.potionLoop.isDue(after: CombatLoopRuntime.fixedStepSeconds)
            == true,
            let chosen = owner.magics[key]?.potion, case let .potion(record) = chosen.item
        else { return }
        let item = magic.refreshed(chosen, of: key, against: target.key)
        guard
            CombatMagicTest.mayCast(item, in: now.situation(paidBy: nil)),
            magic.drink(record, by: key)
        else { return }
        owner.magics[key]?.potionLoop.drank()
        noteUse(of: item, in: .potion, now: now)
    }

    // MARK: - What a use leaves behind

    func noteUse(
        of item: CombatMagicItem, in place: CombatFighterMagic.Place,
        now: CombatLoopRuntime.SituationReads
    ) {
        owner.magics[key]?.noteUse(of: item)
        noteRestored(item, in: place, now: now)
    }

    /// The `Health` sum is not tested in plain bleedout.
    func noteRestored(
        _ item: CombatMagicItem, in place: CombatFighterMagic.Place,
        now: CombatLoopRuntime.SituationReads
    ) {
        let kind = item.use.kind
        guard kind.isRestore else { return }
        let share = world.combatHealthFraction(of: key)
        let isHealth = kind == .restoreHealth
        let maximum = isHealth
            ? world.combatHealth(of: key) / max(share, 0.001) : now.caster.magickaMaximum
        let limit = CombatRestoreLimits(defensive: now.style.defensiveMultiplier)
            .limit(of: kind)
        owner.magics[key]?.noteRestored(
            item, in: place,
            cap: isHealth && world.combatMagic.isInPlainBleedout(key)
                ? .infinity : (limit + CombatMagicTest.restoreSlack) * maximum
        )
    }
}
