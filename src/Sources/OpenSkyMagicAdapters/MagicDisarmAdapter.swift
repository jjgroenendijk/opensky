// The Disarm effect in the loaded world: what the target holds, and its weapon falling from
// the hand (docs/skyrim/magic/world-effects.md#disarm).

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagic
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

/// What `MagicDisarmAdapter` reads from the session.
@MainActor
public protocol MagicDisarmHost: AnyObject, SendableMetatype {
    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)?
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var inventory: any InventoryPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

@MainActor
struct MagicDisarmAdapter {
    let game: any MagicDisarmHost

    /// Nil for an actor that is not loaded.
    func target(_ key: ReferenceKey) -> DisarmTarget? {
        guard game.actorWorld.actorValueHolder(for: key) != nil else { return nil }
        let isPlayer = key == .player
        let actions = isPlayer
            ? game.combat.playerActionFacts : game.combat.loop?.actionFacts(of: key)
        let flags = game.scripts.bridge?.actorFlags(of: key) ?? []
        var target = DisarmTarget()
        target.holdsLooseWeapon = holdsLooseWeapon(key)
        target.isWeaponDrawn = isPlayer
            ? game.combat.isWeaponDrawn : game.actorPlayback(for: key)?.weaponsDrawn == true
        target.isDead = game.combat.combatActor(key: key)?.isDead == true
        target.isInvulnerable = !flags.isDisjoint(with: [.ghost, .invulnerable])
            || isPlayer && game.actorValues.runtime?.godMode == true
        target.isEssential = flags.contains(.essential)
        target.isAttacking = actions?.attackState.isAttacking == true
        target.isStaggered = actions?.isStaggered == true
        return target
    }

    private func holdsLooseWeapon(_ key: ReferenceKey) -> Bool {
        guard
            let item = game.inventory.itemConditions.conditionEquipment(of: key)?.rightWeapon?.item
        else { return false }
        let weapon = game.inventory.runtime?.inventory.baselines.items.weapon(item)
        return weapon.map { $0.flags.isDisjoint(with: [.cannotDrop, .embeddedWeapon]) } == true
            && !game.inventory.scriptItems.isQuestItem(item)
    }

    /// The weapon appears at the place and angle it had in the hand, with no push.
    func dropWeapon(of key: ReferenceKey) -> Bool {
        let streamer = game.streamer
        let weapon = game.inventory.itemConditions.conditionEquipment(of: key)?.rightWeapon
        let node = ActorAttachmentBone.drawnNode(for: weapon?.animationType, offHand: false)
        guard
            let holder = streamer.inventoryHolder(of: key),
            let cell = key == .player
            ? streamer.currentCellLocation : streamer.cellLocation(of: key),
            let hand = game.effectsWorld.effectBones(of: key)[node]
        else { return false }
        let dropped = game.inventory.itemActions.dropHeldWeapon(
            of: holder,
            at: DropPlacement(
                location: cell, worldspace: streamer.residentWorldspace,
                position: SIMD3(hand.columns.3.x, hand.columns.3.y, hand.columns.3.z),
                rotation: MatrixMath.eulerAngles(of: MatrixMath.orientation(of: hand))
            )
        ) != nil
        if dropped {
            game.combat.loop?.noteDisarm(of: key)
        }
        return dropped
    }
}

extension MagicWorldAdapter {
    public func disarmTarget(_ key: ReferenceKey) -> DisarmTarget? {
        MagicDisarmAdapter(game: disarmHost).target(key)
    }

    public func dropRightHandWeapon(of key: ReferenceKey) -> Bool {
        MagicDisarmAdapter(game: disarmHost).dropWeapon(of: key)
    }
}
