// The weapons that lie near a fighter, in the loaded cells
// (docs/skyrim/combat/weapon-pickup.md#which-weapons-count).

import OpenSkyActorsInterface
import OpenSkyBehavior
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `CombatPickupAdapter` reads from the session.
@MainActor
public protocol CombatPickupHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var audio: any AudioPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
    var crime: any CrimePort { get }
    var idleWorld: any IdleWorldPort { get }
    var inventory: any InventoryPort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var magic: any MagicPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatPickupAdapter: CombatPickupPort {
    let game: any CombatPickupHost
    let raceFlags: (ReferenceKey) -> Race.Flags?
    let weaponRule: (ReferenceKey) -> RaceWeaponRule

    /// How near its bow an arrow lies.
    static let arrowReach: Float = 384
    static let action = "ActionActivate"
    static let takeEvent = "PickUp"
    /// The failure of an idle whose files are not here yet.
    static let loadingFailure = "loading"

    /// A race whose `VNAM` allows no type uses no equipment.
    public func mayPickUp(_ key: ReferenceKey) -> Bool {
        raceFlags(key)?.contains(.canPickUpItems) == true
            && weaponRule(key).equipmentTypes != 0
    }

    public func walkLength(of key: ReferenceKey, _ walk: CombatWalk) -> Float? {
        game.streamer.actors.npcCombatPathLength(
            of: key, to: walk.goal, along: walk.limits, within: walk.tolerance
        )
    }

    public func staff(_ item: FormID, of key: ReferenceKey) -> NPCMagicSource? {
        game.actorWorld.actorValueHolder(for: key)
            .flatMap { game.magic.npcSources.staff(item, for: $0) }
    }

    // MARK: - The search

    public func weapons(
        near feet: SIMD3<Float>, within reach: Float, for key: ReferenceKey
    ) -> [CombatWeaponPlace] {
        guard let items else { return [] }
        let entries = game.streamer.residentReferenceIndex().sortedEntries()
            .filter { $0.key != key && $0.key != .player }
        let loose = entries.compactMap { loose($0, in: items) }
            .filter { simd_distance($0.point, feet) <= reach + Self.arrowReach }
        let holders = entries.flatMap { entry -> [CombatWeaponPlace] in
            guard
                !isItem(entry, in: items), let point = position(of: entry),
                simd_distance(point, feet) <= reach, opens(entry, for: key)
            else { return [] }
            return held(by: entry, at: point)
        }
        let onGround = loose.filter { simd_distance($0.point, feet) <= reach }.map { found in
            var place = CombatWeaponPlace(
                reference: found.key, item: found.item, point: found.point, isOnGround: true
            )
            place.radius = radius(of: found.item)
            place.charge = charge(of: found.item, on: found.key, held: 1)
            return place
        }
        return (onGround + holders).compactMap { place in
            guard let weapon = items.weapon(place.item), isTaken(weapon) else { return nil }
            guard weapon.animationType == .bow else { return place }
            var bow = place
            bow.arrows = arrows(near: place.point, among: loose, in: items)
            return bow.arrows == nil ? nil : bow
        }
    }

    /// A weapon or an arrow that lies in the world.
    private struct Loose {
        let key: ReferenceKey
        let item: FormID
        let point: SIMD3<Float>
    }

    private var items: ItemDefinitionStore? {
        game.inventory.runtime?.inventory.baselines.items
    }

    private func loose(_ entry: RuntimeReferenceEntry, in items: ItemDefinitionStore) -> Loose? {
        guard
            isItem(entry, in: items), isInWorld(entry), let placed = entry.placedReference,
            let point = position(of: entry)
        else { return nil }
        return Loose(key: entry.key, item: placed.base, point: point)
    }

    private func isItem(_ entry: RuntimeReferenceEntry, in items: ItemDefinitionStore) -> Bool {
        guard let base = entry.placedReference?.base else { return false }
        return items.weapon(base) != nil || items.archeryAmmunition(base) != nil
    }

    private func isTaken(_ weapon: Weapon) -> Bool {
        weapon.flags.isDisjoint(with: [.nonPlayable, .cannotDrop])
            && !game.inventory.scriptItems.isQuestItem(weapon.formID)
    }

    private func isInWorld(_ entry: RuntimeReferenceEntry) -> Bool {
        let state = game.worldState.resolvedState(for: entry)
        return state.enableState.isEnabled && !state.deletion.isDeleted
    }

    private func position(of entry: RuntimeReferenceEntry) -> SIMD3<Float>? {
        guard entry.placedActor == nil else {
            return game.actorWorld.combatActor(key: entry.key)?.feet
        }
        return game.worldState.resolvedState(for: entry).transform.position
    }

    /// The arrows with the most damage near the bow, and the nearest of equal ones.
    private func arrows(
        near bow: SIMD3<Float>, among loose: [Loose], in items: ItemDefinitionStore
    ) -> CombatWeaponPlace.Arrows? {
        let rank = { (found: Loose) in
            (items.archeryAmmunition(found.item)?.damage ?? 0, -simd_distance(found.point, bow))
        }
        return loose.filter { found in
            items.archeryAmmunition(found.item)?.isBolt == false
                && simd_distance(found.point, bow) <= Self.arrowReach
        }
        .max { rank($0) < rank($1) }
        .map { best in
            CombatWeaponPlace.Arrows(
                reference: best.key, item: best.item, point: best.point,
                radius: radius(of: best.item)
            )
        }
    }

    // MARK: - Containers and bodies

    /// Whether `key` may look into `entry`: a dead actor, or a container it can open.
    private func opens(_ entry: RuntimeReferenceEntry, for key: ReferenceKey) -> Bool {
        guard entry.placedActor == nil else {
            return game.actorWorld.combatActor(key: entry.key)?.isDead == true
        }
        guard
            let base = entry.placedReference?.base,
            game.streamer.placedRecords?.recordType(ofBase: base) == "CONT", isInWorld(entry)
        else { return false }
        guard let lock = lock(on: entry.key) else { return true }
        return owns(entry.key, key) || holds(lock.key, key)
    }

    /// The lock of `reference`, or nil when it is open.
    private func lock(on reference: ReferenceKey) -> ReferenceLockState? {
        game.scripts.bridge?.lockState(for: reference).flatMap { $0.isLocked ? $0 : nil }
    }

    private func owns(_ reference: ReferenceKey, _ key: ReferenceKey) -> Bool {
        game.crime.crimeOwner(of: reference)
            .map { game.crime.crimeActor(key).mayUse($0) } ?? false
    }

    private func holds(_ item: FormID?, _ key: ReferenceKey) -> Bool {
        guard let item else { return false }
        return count(of: item, in: key) > 0
    }

    private func count(of item: FormID, in key: ReferenceKey) -> Int32 {
        contents(of: key)?.count(of: item) ?? 0
    }

    private func contents(of key: ReferenceKey) -> ReferenceInventoryState? {
        guard
            let inventory = game.inventory.runtime?.inventory,
            let holder = game.streamer.inventoryHolder(of: key)
        else { return nil }
        return inventory.inventory(of: holder)
    }

    private func held(
        by entry: RuntimeReferenceEntry, at point: SIMD3<Float>
    ) -> [CombatWeaponPlace] {
        guard let items, let contents = contents(of: entry.key) else { return [] }
        let base = entry.placedActor?.base ?? entry.placedReference?.base
        return Set(contents.stacks.map(\.item)).sorted { $0.rawValue < $1.rawValue }
            .compactMap { item in
                let count = contents.count(of: item)
                guard count > 0, items.weapon(item) != nil else { return nil }
                var place = CombatWeaponPlace(
                    reference: entry.key, item: item, point: point, isOnGround: false
                )
                place.radius = base.map(radius) ?? 0
                place.charge = charge(of: item, on: entry.key, held: count)
                return place
            }
    }

    /// The charge of the best copy. One with no charge of its own is full.
    private func charge(of item: FormID, on key: ReferenceKey, held count: Int32) -> Float? {
        guard items?.weapon(item)?.animationType == .staff else { return nil }
        return game.worldState.component(ItemCopyState.self, for: key)?
            .bestCopy(of: item, held: count)?.charge
            ?? game.magic.weaponEnchantments.enchantmentProfile(of: item, on: nil)?.capacity
    }

    private static let half: Float = 0.5

    /// Half the horizontal diagonal of the `OBND` of a base record.
    private func radius(of base: FormID) -> Float {
        guard
            let keywords = game.combatRecords?.locationKeywords,
            let id = keywords.resolvedID(base, fromPlugin: FormIDResolver.loadOrderSpaceName),
            let bounds = keywords.bounds(of: id)
        else { return 0 }
        let size = SIMD3<Float>(bounds.maximum) - SIMD3<Float>(bounds.minimum)
        return simd_length(SIMD2(size.x, size.y)) * Self.half
    }

    // MARK: - The take

    public func isThere(_ goal: CombatPickupGoal) -> Bool {
        guard let entry = game.streamer.referenceEntry(key: goal.reference) else { return false }
        guard goal.isOnGround else { return count(of: goal.item, in: goal.reference) > 0 }
        return entry.placedReference?.base == goal.item && isInWorld(entry)
    }

    public func play(_ goal: CombatPickupGoal, by key: ReferenceKey) -> CombatPickupClip {
        guard goal.isOnGround else {
            openSound(of: goal)
            return .none
        }
        guard
            let report = game.idleWorld.idles.fireAction(
                Self.action, on: key, target: goal.reference
            )
        else { return .none }
        if let failure = report.failure {
            return failure == Self.loadingFailure ? .loading : .none
        }
        let event = report.plan?.triggers.first { $0.name == Self.takeEvent }
        return .playing(
            takesAt: event?.seconds(inClipOf: report.seconds), seconds: report.seconds
        )
    }

    /// The record names no sound here when the open animation plays it.
    private func openSound(of goal: CombatPickupGoal) {
        guard
            let entry = game.streamer.referenceEntry(key: goal.reference),
            let sound = game.streamer.residentInteraction(reference: entry.formID)?
                .sounds?.activation
        else { return }
        game.audio.soundDirector?.playSound(
            formID: sound, source: goal.reference, at: goal.point
        )
    }

    public func take(
        _ goal: CombatPickupGoal, by key: ReferenceKey, asTeammate: Bool
    ) -> CombatPickupTake {
        guard isThere(goal) else { return .gone }
        if
            !goal.isOnGround, lock(on: goal.reference) != nil,
            game.crime.crimeOwner(of: goal.reference) != nil, !owns(goal.reference, key)
        {
            return .refused
        }
        let taken = game.inventoryWorld.run(game.inventory.followerTakes.fighterTake(
            goal.item, from: goal.reference, by: key, asTeammate: asTeammate
        ))
        return taken ? .taken : .gone
    }
}
