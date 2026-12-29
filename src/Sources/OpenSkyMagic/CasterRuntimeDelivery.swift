// Casting by the MGEF DATA delivery value
// (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/MGEF>). Self with an area
// spreads around the caster. Aimed fires the PROJ,
// or for concentration applies to the aim ray target at each renewal. Target Actor and
// Touch apply to the aimed actor; Target Location lands at the aim point or as a rune.
// See docs/skyrim/magic/spell-delivery.md.

import Foundation
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyPhysics

extension CasterRuntime {
    /// Delivers one application of `spell`.
    /// - Returns: how many timed effects were stored.
    public func apply(_ spell: ResolvedSpell, caster: ActorValueHolder) -> Int {
        apply(spell, caster: caster, dual: false)
    }

    /// One application of a spell whose delivery takes it away from the caster.
    ///
    /// - Returns: how many timed effects were stored, which is zero for a
    ///   projectile — the effects land when it does, not when it is fired.
    public func deliverAway(
        _ payload: SpellPayload,
        spell: ResolvedSpell,
        caster: ActorValueHolder,
        world: any CasterWorld
    ) -> Int {
        let delivery = spell.data?.delivery ?? .selfTarget
        switch delivery {
        case .aimed where spell.data?.castingType != .concentration:
            guard world.fireSpellProjectile(payload) else { return 0 }
            tally.noteProjectile()
            return 0
        case .aimed where world.launchesFlame(payload):
            // The flame hits through its own launches, not through the aim ray.
            return 0
        case .aimed:
            return world.apply(
                payload,
                at: world.handAim(within: spell.data?.range ?? 0, of: payload)
            )
        case .targetActor:
            return world.apply(
                payload, at: world.targetActorAim(within: spell.data?.range ?? 0, of: payload)
            )
        case .touch:
            return world.applyTouch(payload)
        case .targetLocation:
            return world.deliverToLocation(payload, spell: spell, caster: caster)
        case .selfTarget, .unknown:
            // Unreachable: `SpellDelivery.isImplemented` refused these before
            // the cast started, and self delivery never gets here. Returning
            // zero rather than trapping keeps a mod-authored delivery this
            // build has not seen a no-op instead of a crash.
            return 0
        }
    }
}

extension CasterWorld {
    /// A touch that finds nobody is centred on the caster, for the entries with an area.
    func applyTouch(_ payload: SpellPayload) -> Int {
        let candidates = spellHitCandidates()
        let struck = touchTarget(of: payload.caster)
        let centre = candidates.first { $0.key == struck ?? payload.caster }?.centre
        return apply(payload, at: SpellAim(
            target: struck, position: centre ?? SIMD3(), candidates: candidates
        ))
    }

    /// Applies `payload` to what an aim reaches.
    ///
    /// An aim that reaches nobody applies nothing and is not an error: sweeping
    /// a beam off a target between two applications is ordinary play, and the
    /// cast keeps running and keeps costing.
    func apply(_ payload: SpellPayload, at aim: SpellAim) -> Int {
        let targets = SpellHitTargeting.targets(
            of: payload,
            landing: (aim.position, aim.target),
            candidates: aim.candidates,
            excluding: payload.caster
        )
        guard !targets.isEmpty else { return 0 }
        let report = applySpellHit(SpellHit(
            payload: payload, targets: targets, impact: aim.position
        ))
        return report.storedCount
    }

    /// A self cast. CK wiki "Spell": "effects with a non-zero Area are AoEs centered
    /// at the caster, affecting every actor in range *except* the caster".
    func applyFromSelf(
        _ payload: SpellPayload,
        spell: ResolvedSpell,
        caster: ActorValueHolder
    ) -> Int {
        let onCaster = payload.entries.filter { $0.area == 0 }
        var stored = 0
        if !onCaster.isEmpty {
            stored = applyCastEffects(
                onCaster,
                origin: (spell.sourcePlugin, ActiveEffectSource(kind: .spell, record: spell.key)),
                caster: caster.key,
                on: caster
            )
        }
        guard onCaster.count < payload.entries.count else { return stored }
        let candidates = spellHitCandidates()
        guard let centre = candidates.first(where: { $0.key == caster.key }) else { return stored }
        let position = centre.feet + SIMD3(0, 0, centre.capsule.height / 2)
        let targets = SpellHitTargeting.targets(
            of: payload, landing: (position, nil), candidates: candidates, excluding: caster.key
        )
        guard !targets.isEmpty else { return stored }
        let report = applySpellHit(SpellHit(
            payload: payload, targets: targets, impact: position
        ))
        return stored + report.storedCount
    }
}
