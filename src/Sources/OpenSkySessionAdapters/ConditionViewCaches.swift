// The condition views the live context keeps across frames, each with the inputs
// it was built from. See docs/opensky/saves/runtime-state.md#caching-derived-views.

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorldState

@MainActor
public final class ConditionViewCaches {
    let deaths = RevisionCache<DeathViewKey, DeathView>()
    let markers = RevisionCache<MarkerViewKey, Set<ReferenceKey>>()
    let addedListEntries = RevisionCache<AddedListViewKey, [ReferenceKey: [ReferenceKey]]>()
    public let inventory = RevisionCache<InventoryViewKey, InventoryConditionResolution>()
    let actors = RevisionCache<ActorViewKey, [ReferenceKey: ActorConditionState]>()
}

/// A script's edit of a form list is a write of its scripted state.
struct AddedListViewKey: Hashable {
    let store: ObjectIdentifier
    let edits: UInt64
}

/// A death is an `ActorDeathState` write. A spawned actor's base is known only while
/// its cell is resident, so the resident cells are part of the key.
struct DeathViewKey: Hashable {
    let store: ObjectIdentifier
    let streamer: ObjectIdentifier?
    let cells: Set<CellSceneLocation>?
    let deaths: UInt64
}

public struct DeathView {
    public var dead: Set<ReferenceKey> = []
    public var counts: [FormID: Int] = [:]

    public init() {}

    /// Counts the dead of each base, and what a `Reset` of an actor changed in that count.
    init(worldState: any WorldStateStorePort, base: (ReferenceKey) -> FormID?) {
        for key in worldState.sortedDirtyKeys() {
            guard let delta = worldState.delta(for: key) else { continue }
            note(key, delta: delta, base: base)
        }
    }

    mutating func note(
        _ key: ReferenceKey, delta: ReferenceStateDelta, base: (ReferenceKey) -> FormID?
    ) {
        let isDead = delta.component(ActorDeathState.self)?.isDead == true
        let change = delta.component(ScriptedReferenceState.self)?
            .value(ScriptedStateName.deadCountChange) ?? 0
        guard isDead || change != 0 else { return }
        // A death of an actor placed with a temporary base counts for that base only.
        let isRecord = delta.component(PlacedTemporaryBase.self) == nil
        note(key, isDead: isDead, change: Int(change), base: isRecord ? base(key) : nil)
    }

    mutating func note(_ key: ReferenceKey, isDead: Bool, change: Int, base: FormID?) {
        if isDead {
            dead.insert(key)
        }
        if let base {
            counts[base, default: 0] += (isDead ? 1 : 0) + change
        }
    }
}

struct MarkerViewKey: Hashable {
    let store: ObjectIdentifier
    let markers: UInt64
    let references: [ReferenceKey]
}

/// The player's item stacks and equip flags are inventory writes. Equipment is read live,
/// so it needs no key.
public struct InventoryViewKey: Hashable {
    public let runtime: ObjectIdentifier
    public let writes: UInt64
    public let hasEquipment: Bool
}

/// The NPC states only: the player's also reads its gait, melee graph and race menu,
/// so it is built fresh every frame.
struct ActorViewKey: Hashable {
    let store: ObjectIdentifier
    let writes: UInt64
    let playerLevel: Int
    let hasInventory: Bool
    let actors: [ActorViewMember]
    /// Nil without a combat loop, where an NPC reports no action at all.
    let phases: [ReferenceKey: CombatBehaviorPhase]?
    /// A draw moves on inside one phase, so it keys the view too.
    let draws: [ReferenceKey: WeaponDrawState]?
}

struct ActorViewMember: Hashable {
    let holder: ActorValueHolder
    let isDead: Bool
}
