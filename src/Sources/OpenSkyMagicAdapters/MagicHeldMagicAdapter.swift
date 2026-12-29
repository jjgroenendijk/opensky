import OpenSkyCombatInterface
import OpenSkyEffects
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `MagicHeldMagicAdapter` reads from the session.
@MainActor
public protocol MagicHeldMagicHost: AnyObject, SendableMetatype {
    var actorGraphs: any ActorGraphPort { get }
    var combat: any CombatPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var mapWorld: any MapWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var renderer: (any RendererPort)? { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `MagicWorldAdapter`, over its own narrow host.
public struct MagicHeldMagicAdapter {
    public let game: any MagicHeldMagicHost
    public let state: MagicPartState
    public let summonedActors: MagicSummonedActorsAdapter
    public let spellDelivery: MagicSpellDeliveryAdapter
}

extension MagicHeldMagicAdapter {
    public func commandActor(_ actor: ReferenceKey, for caster: ReferenceKey) {
        summonedActors.enlist(actor, for: caster)
    }

    public var playerRace: FormID? {
        game.menuWorld.race(of: .player)
    }

    public func aliasSpells(of key: ReferenceKey) -> Set<ReferenceKey> {
        game.scripts.bridge?.questRuntime?.aliasResolution().aliasSpells(of: key) ?? []
    }

    public func putWeaponsAway(of key: ReferenceKey) {
        if key == .player {
            game.combat.melee?.setWeaponDrawn(false)
        } else {
            _ = game.actorGraphs.raise(AggroRadiusRule.sheatheEvent, on: key)
        }
    }

    public func markEaten(_ key: ReferenceKey) {
        MagicLights(owner: self).markEaten(key)
    }

    public func aimRay(of key: ReferenceKey) -> MagicAimRay? {
        if key == .player {
            guard let gameSession = game.gameSession else { return nil }
            return MagicAimRay(
                origin: gameSession.freeFlyCamera.position,
                direction: simd_normalize(gameSession.freeFlyCamera.forward)
            )
        }
        guard let eye = spellDelivery.actorCastOrigin(of: key) else { return nil }
        let toward = spellDelivery.castTarget(of: key) - eye
        guard simd_length(toward) > 0 else { return nil }
        return MagicAimRay(origin: eye, direction: simd_normalize(toward))
    }

    /// The player's nearest tracked quest target, reached over the navmesh.
    public func guidePath(for caster: ReferenceKey) -> MagicGuidePath {
        guides.guidePath(for: caster)
    }

    /// A readied enchanted weapon's look. Its enchant shader's flag bit 24 picks the weapon's
    /// blood shape over the whole weapon; the `RFCT` that replaces both is shown whole.
    func showWeaponEnchant(_ visual: WeaponEnchantVisual, on actor: ReferenceKey, shown: Bool) {
        let effects = game.effectsWorld.effects
        let records = effects.records
        let links = [
            records.resolve(visual.shader, fromPlugin: visual.plugin),
            records.resolve(visual.art, fromPlugin: visual.plugin),
            records.resolve(visual.visuals, fromPlugin: visual.plugin)
        ].compactMap(\.self)
        let hold: WeaponHold = visual.isOffHand ? .offHand : visual.isBow ? .bow : .rightHand
        for key in links {
            if shown {
                effects.attach(
                    key,
                    to: .weapon(actor, hold: hold),
                    cause: .enchantment,
                    duration: nil
                )
            } else {
                effects.detach(key, from: .weapon(actor, hold: hold))
            }
        }
    }

    /// Hands the renderer this frame's spell lights: a self-cast light rides the art on its
    /// actor, an aimed one stays where it landed. Projectile and flash lights follow.
    func publishMagicLights() {
        MagicLights(owner: self).publish()
    }

    /// The hand's magic node; nil for an actor with no posed bones.
    func castingLightPosition(_ slot: CastingLightSlot) -> SIMD3<Float>? {
        game.effectsWorld.effectBones(of: slot.caster)[slot.hand.magicNode].map {
            SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z)
        }
    }

    /// Shows or drops the `MGEF` casting light of one caster's hand, written in `plugin`.
    func showCastingLight(
        _ light: FormID, plugin: String, slot: CastingLightSlot, shown: Bool
    ) {
        guard shown else {
            state.castingLights[slot] = nil
            return
        }
        state.castingLights[slot] = game.effectsWorld.effects.records.resolve(
            light,
            fromPlugin: plugin
        )
    }

    /// Hands the renderer how far each dismissed summon has faded, by its reference.
    func publishSummonFades() {
        guard let gameSession = game.gameSession else { return }
        let fades = game.magic.summonFades
        guard !fades.isEmpty || !gameSession.instancePoses.fades.isEmpty else { return }
        gameSession.instancePoses.fades = fades.reduce(into: [:]) { byFormID, entry in
            guard let formID = game.streamer.referenceEntry(key: entry.key)?.formID else { return }
            byFormID[formID.rawValue] = entry.value
        }
    }
}

extension MagicHeldMagicAdapter {
    var guides: MagicGuideReadout {
        MagicGuideReadout(game: game)
    }
}

struct MagicGuideReadout {
    let game: any MagicHeldMagicHost

    /// The nearer of the tracked quest targets and the player's own marker, reached over the
    /// navmesh.
    func guidePath(for caster: ReferenceKey) -> MagicGuidePath {
        guard caster == .player, let start = feet(of: .player) else { return .noMarker }
        let targets = game.mapWorld.questTargets.map(\.position)
            + [game.hud.playerSetMarker].compactMap(\.self)
        guard let target = targets.min(by: { simd_distance($0, start) < simd_distance($1, start) })
        else { return .noMarker }
        let query = NavigationPathQuery(
            start: start, target: target, capsuleRadius: PlayerCapsule.standard.radius
        )
        guard case let .path(path) = game.streamer.findPath(query) else {
            return .noPath
        }
        return .path([start] + path.waypoints + [target])
    }

    func feet(of key: ReferenceKey) -> SIMD3<Float>? {
        guard key != .player else { return game.gameSession?.walkController.feetPosition }
        return game.streamer.npcTransform(for: key)?.position
            ?? game.scripts.bridge?.referenceState(for: key)?.transform.position
    }
}

extension MagicHeldMagicAdapter {
    /// The spell lights the renderer draws, and the eaten mark a feeding leaves.
    struct MagicLights {
        let owner: MagicHeldMagicAdapter

        func publish() {
            let game = owner.game
            guard let renderer = game.renderer else { return }
            let effects = game.effectsWorld
            let spells = MagicLight.shining(game.magic.magicLights)
                .compactMap { light -> RenderPointLight? in
                    let position: SIMD3<Float>? = switch light.anchor {
                    case let .point(point):
                        point
                    case let .actor(key):
                        light.effect.flatMap { effects.effects.artLight(of: $0, on: key) }
                    }
                    return position
                        .flatMap { effects.renderLight(light.light, at: $0, strength: 1) }
                }
            let casting = owner.state.castingLights.keys.sorted {
                ("\($0.caster)", $0.hand.rawValue) < ("\($1.caster)", $1.hand.rawValue)
            }.compactMap { slot in
                owner.state.castingLights[slot].flatMap { light in
                    owner.castingLightPosition(slot).flatMap {
                        effects.renderLight(light, at: $0, strength: 1)
                    }
                }
            }
            renderer.transientPointLights = spells + casting + effects.projectileAndFlashLights()
        }

        func markEaten(_ key: ReferenceKey) {
            owner.game.scripts.bridge?.updateScriptedState(of: key) {
                $0.setFlag(ScriptedStateName.eaten, true)
            }
        }
    }
}
