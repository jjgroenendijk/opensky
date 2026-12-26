// The looks of landed spells and race abilities: which hit shader and art attach, and what
// ends them (docs/skyrim/formats/magic-records.md, flag bit 12).

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyRenderCore
import OpenSkyRendering

extension EffectsCoordinator {
    /// One landed spell: the modifier when the player was hit, and the hit shader and art
    /// on each target. `detonateAreaExplosions(of:)` runs after, because an explosion
    /// starts its own modifier on the same image-space state.
    public func handleSpellHit(_ event: SpellHitEvent, imageSpace: inout ImageSpaceState) {
        spellHitCount += 1
        let targets = event.hit.targets.map(\.key)
        var started = 0
        var attached = 0
        for link in event.links {
            if
                targets.contains(.player),
                let modifier = records.resolve(link.imageSpaceModifier, fromPlugin: link.plugin),
                records.startModifier(modifier, on: &imageSpace, strength: 1)
            {
                started += 1
            }
            attached += attachHitEffects(link, to: targets, caster: event.hit.payload.caster)
        }
        lastSpellHit = "\(event.hit.payload.name): \(targets.count) target(s), "
            + "\(attached) effect(s), \(started) image-space modifier(s)"
    }

    /// The look of an actor's race abilities: with Effects Persist the hit shader and art
    /// stay, because the ability never ends; without it they play once.
    public func attachLasting(_ links: [SpellHitEffectLinks], to actor: ReferenceKey) {
        for link in links {
            for (effect, plugin) in link.hitEffects {
                guard
                    let key = records.resolve(effect, fromPlugin: plugin),
                    let spec = records.visualEffectSpec(key)
                else { continue }
                visualEffects.attach(
                    spec,
                    to: .actor(actor),
                    cause: .race,
                    duration: link.persists ? nil : Self.instantDuration(of: spec)
                )
            }
        }
    }

    /// Ends the hit looks whose active effect ended or was dispelled.
    func endFinishedLooks() {
        visualEffects.removeEnded { [world] effect, owner in
            world?.hasActiveEffect(effect, on: owner) == true
        }
    }

    private func attachHitEffects(
        _ link: SpellHitEffectLinks, to targets: [ReferenceKey], caster: ReferenceKey
    ) -> Int {
        guard goreEnabled || !link.isGory else { return 0 }
        var attached = 0
        for (slot, (effect, plugin)) in link.hitEffects.enumerated() {
            let facing = slot == SpellHitEffectLinks.artSlot && link.artFacesCaster ? caster : nil
            guard
                let key = records.resolve(effect, fromPlugin: plugin),
                let spec = records.visualEffectSpec(key)
            else { continue }
            let instant = link.isAbsorb && absorbVisualSeconds > 0
                ? absorbVisualSeconds
                : Self.instantDuration(of: spec)
            for target in targets {
                let followed = followedEffect(of: link, on: target)
                let id = visualEffects.attach(
                    spec,
                    to: .actor(target),
                    cause: .spellHit,
                    duration: followed == nil ? link.lastingSeconds ?? instant : nil,
                    facing: facing,
                    replacesMembrane: world?.stacksMembranes(on: target) != true,
                    magicEffect: followed
                )
                attached += id == nil ? 0 : 1
            }
        }
        return attached
    }

    /// The active effect a persisting look ends with. Nil when none runs on `target`, as for
    /// an effect that changes no actor value, so the look keeps its own time.
    private func followedEffect(
        of link: SpellHitEffectLinks, on target: ReferenceKey
    ) -> ReferenceKey? {
        guard
            link.persists, let effect = link.magicEffect,
            world?.hasActiveEffect(effect, on: target) == true
        else { return nil }
        return effect
    }

    /// How long a look that plays once stays.
    private static func instantDuration(of spec: VisualEffectSpec) -> Float {
        spec.membrane?.hitDuration ?? instantArtDuration
    }

    /// The main effect's explosion at the struck actor. One impact sets off one explosion:
    /// a projectile sets its own off. The other effects still reach the targets, each by its
    /// own conditions.
    public func detonateAreaExplosions(of event: SpellHitEvent) {
        guard !event.hit.payload.isFromProjectile else { return }
        for link in event.links where link.isMain {
            detonateAreaExplosion(link, hit: event.hit)
        }
    }

    private func detonateAreaExplosion(_ link: SpellHitEffectLinks, hit: SpellHit) {
        guard
            link.area > 0,
            let explosion = records.resolve(link.explosion, fromPlugin: link.plugin),
            let struck = hit.targets.first(where: \.isDirect) ?? hit.targets.first
        else { return }
        let payload = hit.payload
        var blast = EffectExplosion(
            explosion: explosion, actor: struck.key, caster: payload.caster
        )
        blast.radius = MagicAreaSettings.documentedDefaults.radius(ofArea: link.area)
            * payload.explosionScale
        blast.isHostile = link.isHostile
        blast.hand = payload.hand
        world?.detonateEffectExplosion(blast)
    }
}
