// The flame of each held spell and each breath, such as Flames or a dragon's fire: where it
// stands, when it launches, and how long it is. See docs/skyrim/magic/flame-spells.md.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

extension MagicHeldMagicAdapter {
    /// Runs one update of every flame, and forgets those whose cast ended.
    func launchHeldFlames(
        _ hands: [ConcentratingHand], voices: [BreathingVoice] = [],
        scripted: [ScriptedChannel] = [], delta: Float
    ) {
        let flames = HeldFlames(owner: self)
        let casts = (hands.map(\.payload) + voices.map(\.payload)).compactMap(flames.cast)
            + scripted.compactMap(flames.cast(of:))
        let held = Set(casts.map(\.slot))
        state.flames = state.flames.filter { held.contains($0.key) }
        game.effectsWorld.effects.showFlames(casts.compactMap { flames.advance($0, by: delta) })
    }

    /// One flame spell being cast.
    struct FlameCast {
        let slot: FlameSlot
        let payload: SpellPayload
        let profile: ProjectileProfile
        /// The scripted cast it belongs to, which aims in its own way.
        var channel: ScriptedChannel?
    }

    /// Where a flame leaves its caster, and the full turn of its model.
    struct FlameStance {
        let aim: SIMD3<Float>
        let transform: float4x4

        var origin: SIMD3<Float> {
            SIMD3(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        }
    }

    /// Launches flames and places their models.
    struct HeldFlames {
        let owner: MagicHeldMagicAdapter

        /// Nil for a spell without a flame.
        func cast(_ payload: SpellPayload) -> FlameCast? {
            guard
                let profile = owner.spellDelivery.launchProfile(of: payload),
                profile.kind == .flame
            else { return nil }
            return FlameCast(
                slot: FlameSlot(caster: payload.caster, hand: payload.hand), payload: payload,
                profile: profile
            )
        }

        func cast(of channel: ScriptedChannel) -> FlameCast? {
            cast(channel.payload).map {
                FlameCast(
                    slot: FlameSlot(caster: channel.source, hand: nil, isScripted: true),
                    payload: $0.payload, profile: $0.profile, channel: channel
                )
            }
        }

        private func stance(of cast: FlameCast) -> FlameStance? {
            guard let channel = cast.channel else { return stance(of: cast.slot) }
            return owner.spellDelivery.scripted.shooter(
                channel.source, toward: channel.target, casting: cast.payload,
                flying: cast.profile
            ).map {
                FlameStance(
                    aim: $0.aim, transform: VisualEffectRuntime.facing($0.origin, forward: $0.aim)
                )
            }
        }

        /// Launches the flame when it is due, and gives it as it now shows.
        func advance(_ cast: FlameCast, by delta: Float) -> LiveFlame? {
            guard let stance = stance(of: cast) else { return nil }
            var flame = owner.state.flame(in: cast.slot)
            let interval = cast.profile.visuals.relaunchInterval
            if HeldFlame.launches(&flame.timer, by: delta, interval: interval) {
                flame.lengthShare = launch(cast, from: stance)
            }
            owner.state.flames[cast.slot] = flame
            let sinceLaunch = interval - (flame.timer ?? interval)
            guard
                sinceLaunch <= HeldFlame.shownAfterLaunch, let model = cast.profile.visuals.model
            else { return nil }
            let scale = SIMD3(repeating: cast.profile.visuals.scale)
            return LiveFlame(
                number: flame.number, model: model,
                transform: stance.transform * float4x4(diagonal: SIMD4(scale, 1)),
                light: owner.game.effectsWorld.effects.records.resolve(
                    cast.profile.visuals.light,
                    fromPlugin: owner.game.combat.explosions.itemPlugin
                ),
                lengthShare: flame.lengthShare
            )
        }

        private func launch(_ cast: FlameCast, from stance: FlameStance) -> Float {
            let combat = owner.game.combat
            guard let runtime = combat.archery else { return 1 }
            let caster = cast.slot.caster
            let angle = cast.profile.visuals.model.flatMap {
                owner.game.effectsWorld.effects.widestDeclinationVariation(ofModel: $0)
            }.map(HeldFlame.ringAngle(declinationVariation:)) ?? HeldFlame.ringAngle
            return runtime.projectiles.launchFlame(
                ProjectileShot.spell(profile: cast.profile, payload: cast.payload),
                from: ProjectileShooter(
                    key: caster, origin: stance.origin, aim: stance.aim, isFirstPerson: false,
                    location: caster == .player ? combat.projectileShooter.location
                        : owner.game.streamer.cellLocation(of: caster)
                ),
                rays: HeldFlame.directions(
                    along: stance.aim, turn: owner.state.flameRandom.unit() * HeldFlame.fullTurn,
                    angle: angle
                )
            )
        }

        /// The casting node, turned to the aim without a roll; a race that aims from its node
        /// takes the aim from it. Nil while nothing gives the caster an aim.
        func stance(of slot: FlameSlot) -> FlameStance? {
            let world = owner.game.effectsWorld
            let node = world.effectBones(of: slot.caster)[
                slot.hand?.magicNode ?? MagicCastNode.head
            ]
            let aimsFromNode = world.race(of: slot.caster)?.flags
                .contains(.aimsFromMagicNode) == true
            let place = node.map {
                SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z)
            }
            if let node, let place, aimsFromNode, let aim = HeldFlame.aim(ofNode: node) {
                return FlameStance(
                    aim: aim, transform: VisualEffectRuntime.facing(place, forward: aim)
                )
            }
            let ray = owner.aimRay(of: slot.caster)
            guard let origin = place ?? ray?.origin else { return nil }
            let toward = slot.caster == .player
                ? ray?.direction ?? .zero
                : owner.spellDelivery.castTarget(of: slot.caster) - origin
            guard simd_length(toward) > 0 else { return nil }
            let aim = simd_normalize(toward)
            return FlameStance(
                aim: aim, transform: VisualEffectRuntime.facing(origin, forward: aim)
            )
        }
    }
}
