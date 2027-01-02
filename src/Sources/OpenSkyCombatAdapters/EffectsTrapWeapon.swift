// The shots that a script fires from an object, such as a trap.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `EffectsTrapWeapon` reads from the session.
@MainActor
public protocol EffectsTrapWeaponHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var objectAnimationWorld: any ObjectAnimationWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// A weapon a script fires from an object, such as a trap's bow, for
/// `EffectsTrapControlAdapter`.
struct EffectsTrapWeapon {
    let game: any EffectsTrapWeaponHost

    /// The CK wiki "Fire - Weapon": a shot from a non-actor needs `akAmmo`, spends no
    /// ammunition, and leaves along the source's heading. Its damage is the weapon's
    /// plus the arrow's, with no skill or perk, and the weapon's enchantment applies.
    func fireWeapon(
        _ weapon: ReferenceKey, from source: ReferenceKey, ammunition: ReferenceKey?
    ) -> Bool {
        guard
            let items = game.combat.items, let bridge = game.scripts.bridge,
            let runtime = game.combat.archery,
            let weaponID = bridge.localFormID(of: weapon), let bow = items.weapon(weaponID),
            let arrow = ammunition.flatMap(bridge.localFormID(of:))
                .flatMap(items.archeryAmmunition) ?? equippedAmmunition(of: source, items: items),
            let shooter = shooter(at: source, nodes: bow.launchNodeNames)
        else { return false }
        var payload = ArrowPayload(
            damage: ArcheryDamage.resolve(
                bowDamage: Float(bow.damage), arrowDamage: arrow.damage
            ),
            weapon: weaponID,
            ammunition: arrow.item,
            enchantment: game.magic.weaponEnchantments.enchantmentProfile(of: weaponID)
        )
        payload.spendsAmmunition = false
        payload.impactDataSet = bow.impactDataSet
        let shot = ProjectileShot(profile: arrow.profile, payload: .arrow(payload))
        return runtime.projectiles.fire(shot, from: shooter) != nil
    }

    /// The ammunition an actor wears. An object wears none
    /// (docs/skyrim/physics/traps.md#firing-a-weapon).
    func equippedAmmunition(
        of source: ReferenceKey, items: ItemDefinitionStore
    ) -> ArcheryAmmunition? {
        guard
            let runtime = game.inventory.runtime,
            let holder = source == .player
            ? runtime.player : game.streamer.residents.inventoryHolder(of: source)
        else { return nil }
        return runtime.inventory.wornItems(of: holder).lazy
            .compactMap { items.archeryAmmunition($0.item) }.first
    }

    /// The profile of a `PROJ` base, or nil for a base that does not fly.
    func projectile(_ base: ReferenceKey) -> ProjectileProfile? {
        game.scripts.bridge?.localFormID(of: base)
            .flatMap { game.combat.items?.projectileProfile($0) }
    }

    /// Launches projectiles that carry nothing from the place of `anchor`, along its heading
    /// and pitch (docs/skyrim/scripting/papyrus-world.md#placing-a-projectile). Each gets a
    /// key of its own, which is its shooter too. Returns the last one.
    func launch(
        _ profile: ProjectileProfile, from anchor: ReferenceKey, count: Int,
        nextKey: () -> ReferenceKey
    ) -> ReferenceKey? {
        guard
            let runtime = game.combat.archery,
            let transform = game.scripts.bridge?.referenceState(for: anchor)?.transform
        else { return nil }
        var last: ReferenceKey?
        for _ in 0 ..< max(1, count) {
            let shooter = ProjectileShooter(
                key: nextKey(), origin: transform.position,
                aim: ExplosionObjectPlacement.direction(of: transform.rotation),
                isFirstPerson: false, location: game.streamer.cellLocation(of: anchor)
            )
            let shot = ProjectileShot(profile: profile, payload: .bare)
            guard runtime.projectiles.fire(shot, from: shooter) != nil else { return last }
            last = shooter.key
        }
        return last
    }

    /// The world position of the first of `nodes` the source's running graph has.
    func launchNode(of source: ReferenceKey, nodes: [String]) -> SIMD3<Float>? {
        guard let entry = game.streamer.referenceEntry(key: source) else { return nil }
        let objects = game.objectAnimationWorld.objects
        for node in nodes {
            if let bone = objects.worldBone(of: entry.formID.rawValue, named: node) {
                return SIMD3(bone.columns.3.x, bone.columns.3.y, bone.columns.3.z)
            }
        }
        return nil
    }

    /// The shot leaves from the source's launch node, else from its position.
    func shooter(at source: ReferenceKey, nodes: [String]) -> ProjectileShooter? {
        guard let transform = game.scripts.bridge?.referenceState(for: source)?.transform else {
            return nil
        }
        return ProjectileShooter(
            key: source,
            origin: launchNode(of: source, nodes: nodes) ?? transform.position,
            aim: ProjectileShooter.headingAim(zRotation: transform.rotation.z),
            isFirstPerson: false,
            location: game.streamer.cellLocation(of: source)
        )
    }
}
