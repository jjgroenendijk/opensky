// The shell around `LockCore` and `LockpickingSession`: lock state in the world
// store, keys and lockpicks in the inventory, perks and skill use through the port.
// See docs/skyrim/world/locks.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
public import OpenSkyProgressionInterface
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What the lock coordinator reads from the rest of the game.
@MainActor
public protocol LockWorld: AnyObject, SkillUseReporting {
    /// The player's current Lockpicking skill.
    var lockpickingSkill: Float { get }
    /// The encounter level at `lock`, which raises a leveled lock: its encounter zone's
    /// level, or the player's level outside a zone.
    func encounterLevel(of lock: ReferenceKey) -> Int
    /// What the player's perks make of `value` at `entryPoint`, with `lock` bound as the
    /// locked reference and `level` answering its `GetLockLevel`.
    func perkValue(
        _ value: Float, at entryPoint: PerkEntryPoint, lock: ReferenceKey, level: UInt8
    ) -> Float
    /// The doors and containers with `XLOC` in the loaded cells.
    func lockables() -> [PlacedInteraction]
    /// An item's display name, for the key a lock names.
    func itemName(_ item: FormID) -> String
    /// The player's Filter Activation perks with `reference` bound as the target.
    /// Non-zero blocks the activation.
    func activationFilter(of reference: ReferenceKey) -> Float
    /// Reports picking `lock` as a crime when it is owned and someone sees it.
    /// Returns the bounty, 0 when nobody saw or the lock is the player's to open.
    func reportLockpickingCrime(on lock: ReferenceKey) -> Int32
    /// Counts one picked lock on the journal's "Locks Picked" stat.
    func countLockPicked()
}

extension LockWorld {
    public func activationFilter(of _: ReferenceKey) -> Float {
        0
    }

    public func reportLockpickingCrime(on _: ReferenceKey) -> Int32 {
        0
    }

    public func countLockPicked() {}
}

/// The perk entry points lockpicking reads, by their xEdit index.
nonisolated public enum LockpickingEntryPoint {
    static let sweetSpot = PerkEntryPoint.modLockpickSweetSpot
    static let startingArc = PerkEntryPoint.setLockpickStartingArc
    static let unbreakable = PerkEntryPoint.makeLockpicksUnbreakable
    public static let keyReward = PerkEntryPoint.modLockpickingKeyRewardChance
    static let crimeChance = PerkEntryPoint.modLockpickingCrimeChance
}

/// The lock a session is picking, as it stood when the session began.
nonisolated struct LockpickingTarget: Sendable {
    let key: ReferenceKey
    /// As stored, so opening it does not fix a leveled lock's level.
    let state: ReferenceLockState
    let difficulty: LockDifficulty
    let perks: LockpickingPerkValues
}

@MainActor
public final class LockCoordinator {
    /// Nil without game data; every lock then reads as unlocked.
    public let items: WorldItemRuntime?
    public let settings: LockpickingSettings
    public let texts: LockTexts
    /// The `LKPK` default object. Nil keeps every lock shut to picking.
    public let lockpickItem: FormID?
    /// Test override: treat the player as carrying every lock's key.
    public var playerCarriesEveryKey = false
    public var random = LockpickingRandom(seed: 0x4F_7065_6E53_6B79)
    let world: any LockWorld
    /// Health of the pick in hand. UESP: it carries over between locks.
    public internal(set) var pickHealth: Float = 1
    public internal(set) var session: LockpickingSession?
    public internal(set) var sessionTarget: InteractionTarget?
    var sessionLock: LockpickingTarget?
    var sessionExperience: Float = 0
    public internal(set) var lastOutcome: LockpickingOutcome?
    public internal(set) var lastAction = LockActionOutcome.idle
    /// The selected lock.
    var selectedLock: FormID?

    var reads: LockReads {
        LockReads(world: world, items: items)
    }

    public init(
        world: any LockWorld,
        items: WorldItemRuntime?,
        data: LockSessionData = LockSessionData()
    ) {
        self.world = world
        self.items = items
        settings = data.settings
        texts = data.texts
        lockpickItem = data.lockpickItem
    }

    // MARK: - Lock state

    /// The lock of the reference behind `interaction`, or nil when it has none. A
    /// leveled lock scales only while it keeps its authored level; Papyrus
    /// `SetLockLevel` fixes it.
    public func lock(of interaction: PlacedInteraction) -> ResolvedLock? {
        reads.lock(of: interaction)
    }

    public func carriesKey(_ key: FormID?) -> Bool {
        guard let key else { return false }
        if playerCarriesEveryKey {
            return true
        }
        guard let items else { return false }
        return items.inventory.count(of: key, in: items.player) > 0
    }

    /// Whether a Filter Activation perk refuses the reference, as a werewolf cannot open doors.
    public func filtersActivation(of reference: FormID) -> Bool {
        reads.filtersActivation(of: reference)
    }

    /// The use-key gate. A Filter Activation perk blocks the press first, as a
    /// werewolf cannot open doors. A carried key unlocks the target, and the press starts again.
    public func gate(_ target: InteractionTarget) -> InventoryResult<ActivationRefusal?> {
        if filtersActivation(of: target.interaction.reference) {
            lastAction = .blockedByPerk(name: target.interaction.name)
            return InventoryResult(.filteredByPerk)
        }
        guard let lock = lock(of: target.interaction) else { return InventoryResult(nil) }
        switch LockCore.decide(lock: lock.shown, carriesKey: carriesKey(lock.state.key)) {
        case .proceed:
            return InventoryResult(nil)
        case let .unlockWithKey(key):
            let unlocked = write(lock.state, locked: false, for: lock.key)
            lastAction = .unlockedWithKey(name: target.interaction.name)
            let notice = texts.keyNotice(
                key: world.itemName(key), isContainer: target.interaction.action == .search
            )
            return InventoryResult(.unlocked, commands: unlocked + [.showNotice(notice)])
        case let .refuse(refusal):
            lastAction = .refused(
                name: target.interaction.name, difficulty: difficulty(of: lock.shown)
            )
            return InventoryResult(refusal)
        }
    }

    public func difficulty(of state: ReferenceLockState) -> LockDifficulty {
        state.difficulty(noviceMaximum: settings.noviceMaximum)
    }

    /// Why a refused press opens no minigame, or nil.
    public func refusalNotice(level: UInt8, pursued: Bool = false) -> LockNotice? {
        let band = LockDifficulty(level: level, noviceMaximum: settings.noviceMaximum)
        return LockCore.refusalNotice(for: band, lockpicks: lockpickCount, pursued: pursued)
    }

    public func labelled(
        _ interaction: PlacedInteraction, isTheft: Bool = false
    ) -> PlacedInteraction {
        LockCore.labelled(
            interaction, lock: lock(of: interaction)?.shown,
            texts: texts, noviceMaximum: settings.noviceMaximum,
            keepsVerb: isTheft && interaction.action == .search
        )
    }

    /// Forces the lock open or shut. The level and key stay as they are.
    public func setLocked(
        _ interaction: PlacedInteraction, locked: Bool
    ) -> InventoryResult<LockActionOutcome> {
        guard let lock = lock(of: interaction) else {
            return InventoryResult(record(.noLock(name: interaction.name)))
        }
        let commands = write(lock.state, locked: locked, for: lock.key)
        return InventoryResult(
            record(.lockChanged(name: interaction.name, locked: locked)), commands: commands
        )
    }

    /// Asks for a prompt refresh, because the lock band in the label changed.
    func write(
        _ state: ReferenceLockState, locked: Bool, for key: ReferenceKey
    ) -> [InventoryCommand] {
        reads.write(state, locked: locked, for: key)
    }

    @discardableResult
    public func record(_ outcome: LockActionOutcome) -> LockActionOutcome {
        lastAction = outcome
        return outcome
    }

    // MARK: - Lockpicking

    public var lockpickCount: Int32 {
        guard let items, let lockpickItem else { return 0 }
        return items.inventory.count(of: lockpickItem, in: items.player)
    }

    /// Starts the minigame on `target`. The sweet spot is drawn from `random`.
    public func beginLockpicking(_ target: InteractionTarget) throws(LockpickingRefusal) {
        guard items != nil else { throw .noRuntime }
        guard let lock = lock(of: target.interaction) else {
            throw .unknownReference(target.interaction.reference)
        }
        guard lock.state.isLocked else { throw .notLocked }
        let difficulty = difficulty(of: lock.shown)
        guard difficulty.isPickable else { throw .requiresKey }
        let picks = lockpickCount
        guard picks > 0 else { throw .noLockpicks }
        let perks = reads.perkValues(lock: lock.key, level: lock.shownLevel)
        let parameters = LockpickingParameters.make(
            difficulty: difficulty,
            skill: world.lockpickingSkill,
            settings: settings,
            perks: perks
        )
        session = LockpickingSession(
            parameters: parameters,
            sweetSpotCenter: random.uniform(in: -parameters.halfArc ... parameters.halfArc),
            picks: picks,
            pickHealth: pickHealth,
            startingOffset: random.uniform(in: -1 ... 1)
        )
        sessionTarget = target
        sessionLock = LockpickingTarget(
            key: lock.key, state: lock.state, difficulty: difficulty, perks: perks
        )
        sessionExperience = 0
        lastAction = .picking(name: target.interaction.name, difficulty: difficulty)
    }
}

/// The lock state, perk, and skill reads of `LockCoordinator`, over its world and items.
struct LockReads {
    let world: any LockWorld
    let items: WorldItemRuntime?

    func lock(of interaction: PlacedInteraction) -> ResolvedLock? {
        guard let items, let entry = items.references?.referenceEntry(formID: interaction.reference)
        else { return nil }
        let delta = items.store.component(ReferenceLockState.self, for: entry.key)
        guard let state = ReferenceLockState.resolve(baseline: interaction.lock, delta: delta)
        else { return nil }
        let shown = LeveledLockRule.shownLevel(of: state, baseline: interaction.lock) {
            world.encounterLevel(of: entry.key)
        }
        return ResolvedLock(
            key: entry.key, state: state, shownLevel: shown,
            isLeveled: LeveledLockRule.scales(state, baseline: interaction.lock)
        )
    }

    func write(
        _ state: ReferenceLockState, locked: Bool, for key: ReferenceKey
    ) -> [InventoryCommand] {
        guard let items else { return [] }
        var updated = state
        updated.isLocked = locked
        items.store.set(updated, for: key, in: items.references?.cellLocation(of: key))
        return [.refreshInteractionTarget]
    }

    func filtersActivation(of reference: FormID) -> Bool {
        guard let entry = items?.references?.referenceEntry(formID: reference)
        else { return false }
        return world.activationFilter(of: entry.key) != 0
    }

    func perkValues(lock: ReferenceKey, level: UInt8) -> LockpickingPerkValues {
        func value(_ start: Float, _ point: PerkEntryPoint) -> Float {
            world.perkValue(start, at: point, lock: lock, level: level)
        }
        return LockpickingPerkValues(
            sweetSpotFactor: value(1, LockpickingEntryPoint.sweetSpot),
            startingArc: value(0, LockpickingEntryPoint.startingArc),
            unbreakable: value(0, LockpickingEntryPoint.unbreakable) > 0,
            keyRewardChance: value(0, LockpickingEntryPoint.keyReward),
            crimeChance: value(1, LockpickingEntryPoint.crimeChance)
        )
    }

    func report(uses: Float, action: SkillAdvanceAction) -> Float {
        guard uses > 0, let items else { return 0 }
        return world.reportSkillUse(SkillUseEvent(
            actor: items.player.key, action: .lockpick, amount: uses, advanceAction: action
        ))
    }
}
