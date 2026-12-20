// App side of `PerkCoordinator` and `ProgressionCoordinator`: builds their
// runtimes from the provider and answers both ports from the session systems.
// The rules live in the coordinators (docs/opensky/core/coordinators.md).

import Foundation
public import OpenSkyCells
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPlayer
public import OpenSkyProgression
public import OpenSkyProgressionInterface
import OpenSkyRuntimeState
public import OpenSkySessionInterface
import OpenSkyWorldConditions
import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What `ProgressionWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol ProgressionWorldHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var inventory: any InventoryPort { get }
    var localizedStringsLoader: (() -> LocalizedStrings)? { get }
    var mapWorld: any MapWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var runtimeState: any RuntimeStatePort { get }
    var streamer: any CellStreamerPort { get }
    var worldData: WorldDataStores? { get }
}

/// Answers `PerkWorld` and `ProgressionWorld` from the session systems `game` owns.
/// Every host a `ProgressionWorldAdapter` part reads, all one object.
public typealias ProgressionWorldHosts =
    ProgressionEffectsHost & ProgressionTrainingHost & ProgressionWorldHost

public final class ProgressionWorldAdapter {
    public let game: any ProgressionWorldHost

    let hosts: any ProgressionWorldHosts

    public var training: ProgressionTrainingAdapter {
        ProgressionTrainingAdapter(
            game: hosts
        )
    }

    public var effects: ProgressionEffectsAdapter {
        ProgressionEffectsAdapter(
            game: hosts
        )
    }

    public init(game: some ProgressionWorldHosts) {
        hosts = game
        self.game = game
    }

    /// The caster takes the runtime when its cast loop is built. The live
    /// conditions carry the globals, so no snapshot of them is kept.
    public func perkRuntime(store worldState: WorldStateStore) -> PerkRuntime? {
        guard let store = game.worldData?.progression.perkStore else { return nil }
        var runtime = PerkRuntime(
            store: worldState, perks: store, conditions: ConditionContext(functions: .standard)
        )
        runtime.liveConditions = { [weak game] references in
            game?.runtimeState.conditionContext(indexing: references) ?? ConditionContext()
        }
        return runtime
    }

    /// Every skill write goes through the actor-value runtime.
    public func progressionData() -> ProgressionSessionData? {
        game.worldData.flatMap { provider in
            game.actorValues.runtime.map { values in
                ProgressionSessionData(
                    values: values,
                    information: provider.progression.actorValueInformation,
                    perkStore: provider.progression.perkStore,
                    skillSettings: provider.progression.skillAdvancementSettings,
                    levelSettings: provider.progression.characterLevelSettings,
                    training: TrainingSettings
                        .resolve(store: provider.gameSettings) { [game] in game.mapWorld.text($0) },
                    texts: ProgressionTexts
                        .resolve(store: provider.gameSettings) { [game] in game.mapWorld.text($0) }
                )
            }
        }
    }

    private func inventoryHolder(of key: ReferenceKey) -> InventoryHolder? {
        key == .player ? .player : game.streamer.inventoryHolder(of: key)
    }
}

extension ProgressionWorldAdapter: PerkWorld {
    public func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder? {
        game.actorWorld.actorValueHolder(for: key)
    }

    public func actorValue(at index: Int32, on holder: ActorValueHolder) -> Float? {
        game.actorValues.runtime?.value(at: index, on: holder)
    }
}

extension ProgressionWorldAdapter: ProgressionWorld {
    /// Only equipped armor counts; clothing trains neither armor skill. The
    /// item index is the melee runtime's, to avoid a second decode.
    public func wornArmor(of key: ReferenceKey) -> WornArmorProfile {
        ArmorReads(owner: self).wornArmor(of: key)
    }

    /// What `item` counts in the armour roll: a piece with a rating counts once, the
    /// race's body piece twice, and the race's shield and a piece with no rating none.
    public static func armouredParts(
        of item: FormID, in items: ItemDefinitionStore, slots: ArmourRollSlots = .standard
    ) -> Int {
        guard let armor = items.armor[item.rawValue] else { return 0 }
        return slots.parts(covering: armor.bodyTemplate?.slots ?? [], rating: armor.armorRating)
    }

    public func conditionContext() -> ConditionContext {
        game.runtimeState.conditionContext()
    }

    public func conditionText(_ condition: Condition) -> String {
        RuntimeStateConditionRunner.describe(condition, registry: .standard)
    }

    public func playerIdentity() -> (name: String, race: String) {
        game.menuWorld.playerNameAndRace
    }

    public func localizedStrings() -> LocalizedStrings? {
        game.localizedStringsLoader?()
    }
}

extension ProgressionWorldAdapter: ProgressionWorldPort {}

extension ProgressionWorldAdapter {
    /// Reads the armour an actor wears.
    struct ArmorReads {
        let owner: ProgressionWorldAdapter
    }
}

extension ProgressionWorldAdapter.ArmorReads {
    /// Only equipped armor counts; clothing trains neither armor skill. The
    /// item index is the melee runtime's, to avoid a second decode.
    func wornArmor(of key: ReferenceKey) -> WornArmorProfile {
        guard
            let equipment = owner.game.inventory.equipment,
            let items = owner.game.combat.items,
            let holder = owner.inventoryHolder(of: key)
        else { return .none }
        var heavy = 0
        var light = 0
        let race = owner.game.effectsWorld.race(of: key)?.details.properties
        let slots = ArmourRollSlots(
            shield: race.map(\.shieldSlots) ?? .shield, body: race.map(\.bodySlots) ?? .body
        )
        for item in equipment.equipped(on: holder) {
            let parts = ProgressionWorldAdapter.armouredParts(of: item, in: items, slots: slots)
            switch items.armorType(item) {
            case .heavy: heavy += parts
            case .light: light += parts
            case .clothing, nil: continue
            }
        }
        return WornArmorProfile(heavyParts: heavy, lightParts: light)
    }
}
