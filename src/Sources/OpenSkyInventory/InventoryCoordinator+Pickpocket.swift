// Pickpocketing: a take from a living actor, or a place into its pocket, rolls the
// chance. A take moves the item stolen and teaches Pickpocket by its value; a failure
// moves nothing and reports the crime. See docs/skyrim/crime/pickpocket.md.

import OpenSkyConditions
import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyProgressionInterface

nonisolated public enum PickpocketText: String, GameSettingTextKey {
    /// The HUD notice when the target notices.
    case caught = "sPickpocketFail"
    /// Follows the target's name, so it starts with a space.
    case caughtBefore = "sNoPickPocketAgain"

    public var fallback: String {
        switch self {
        case .caught: "You've been caught pickpocketing."
        case .caughtBefore: " has already caught you."
        }
    }
}

/// A target that caught the player refuses another try for two game days.
nonisolated public enum PickpocketCooldown {
    public static let days: Float = 2

    public static func refuses(caughtOn day: Float?, today: Float?) -> Bool {
        guard let day, let today else { return false }
        return today - day < days
    }
}

extension InventoryCoordinator.Pickpocketing {
    /// Whether `target` refuses a pickpocket now, because it caught the player lately.
    public func pickpocketRefused(by target: ReferenceKey) -> Bool {
        PickpocketCooldown.refuses(
            caughtOn: coordinator.world.pickpocketCaughtDay(of: target),
            today: coordinator.world.gameDaysPassed
        )
    }

    private func caught(
        by target: InventoryHolder, item: String, chance: Float, runtime: WorldItemRuntime
    ) -> PickpocketOutcome {
        // The target detects the thief before the crime, so it can fight a sneaking one
        // (docs/skyrim/crime/pickpocket.md#a-failure-in-the-game).
        coordinator.world.revealPlayer(to: target.key)
        let crime = runtime.crime?.reportPickpocket(of: target.key, by: .player)
        coordinator.world.notePickpocketCatch(
            on: coordinator.world.gameDaysPassed, chargedTo: crime?.faction, by: target.key
        )
        return .caught(item: item, chance: Int(chance), bounty: crime?.gold ?? 0)
    }

    /// The chance in percent of moving `stack` between the player and `target` now.
    func pickpocketChance(
        _ stack: (item: FormID, count: Int32), move: PocketMove, target: InventoryHolder
    ) -> Float {
        guard let inventory = coordinator.runtime?.inventory else { return 0 }
        let source = move == .take ? target : .player
        let leaving = inventory.leavingCopies(stack.count, of: stack.item, in: source)
        let count = move == .take ? Int(stack.count) : leaving.count { copy in
            copy.owner.map { $0.form == target.actorBase } == true
        }
        return chance(
            of: stack.item,
            value: pieceValue(stack.item, copy: leaving.first) * Float(count),
            weight: inventory.baselines.items.weight(of: stack.item) * Float(stack.count),
            target: target
        )
    }

    /// The card counts the weight of one piece, and the value of one piece or, for a
    /// weightless item, of the whole row (docs/skyrim/crime/pickpocket.md#the-chance).
    public func shownChance(_ row: PocketRow, target: InventoryHolder) -> Int {
        guard let inventory = coordinator.runtime?.inventory else { return 0 }
        let source = row.move == .take ? target : .player
        let copy = row.copy ?? inventory.leavingCopies(1, of: row.item, in: source).first
        let weight = inventory.baselines.items.weight(of: row.item)
        let value = pieceValue(row.item, copy: copy)
        return Int(chance(
            of: row.item, value: weight > 0 ? value : value * Float(row.count),
            weight: weight, target: target
        ))
    }

    /// The value of one piece, with its temper and enchantment.
    private func pieceValue(_ item: FormID, copy: ItemCopy?) -> Float {
        Float(coordinator.runtime?.inventory.value(of: item, copy: copy ?? .plain) ?? 0)
    }

    private func chance(
        of item: FormID, value: Float, weight: Float, target: InventoryHolder
    ) -> Float {
        let world = coordinator.world
        let attempt = PickpocketAttempt(
            thiefSkill: world.pickpocketSkill(of: .player) ?? ActorValueIdentity.skillFloor,
            targetSkill: world.pickpocketSkill(of: target.key) ?? ActorValueIdentity.skillFloor,
            value: value,
            weight: weight,
            detected: world.detectsPlayer(target.key)
        )
        let chance = world.perkModified(
            coordinator.pickpocketSettings.baseChance(attempt),
            at: .modPickpocketChance,
            on: .player,
            subjects: pickpocketSubjects(item, target: target),
            seams: ConditionContext()
        )
        return coordinator.pickpocketSettings.clamped(chance)
    }

    /// The target, and the item for the perks' item tab, such as Cutpurse's gold test
    /// or Poisoned's `IsPoison`.
    private func pickpocketSubjects(_ item: FormID, target: InventoryHolder)
        -> PerkEvaluationSubjects
    {
        PerkEvaluationSubjects(owner: .player, target: target.key)
            .binding(
                .item,
                to: coordinator.runtime?.inventory.baselines.items.conditionSubject(of: item)
            )
    }

    /// Whether a perk entry point that answers yes or no says yes for `item`.
    private func pickpocketPerkAllows(
        _ entryPoint: PerkEntryPoint, item: FormID, target: InventoryHolder
    ) -> Bool {
        coordinator.world.perkModified(
            0, at: entryPoint, on: .player,
            subjects: pickpocketSubjects(item, target: target), seams: ConditionContext()
        ) > 0
    }

    /// One place into `target`'s pocket. It rolls the take chance, so a heavy item is
    /// hard to place. With Should Apply Placed Item (the Poisoned perk) a poison lands
    /// on the target instead of going into the pocket.
    @discardableResult
    public func plant(
        _ item: FormID, count: Int32 = 1, named name: String, into target: InventoryHolder,
        roll: Float
    ) -> PickpocketOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        guard !coordinator.scriptItems.keepsQuestItem(item, from: target.key) else {
            return .failed(coordinator.containerTrade.tradeTexts.questItem)
        }
        let chance = pickpocketChance((item, count), move: .place, target: target)
        guard roll < chance else {
            return caught(by: target, item: name, chance: chance, runtime: runtime)
        }
        do {
            if
                coordinator.consumables.isPoison(item), pickpocketPerkAllows(
                    .shouldApplyPlacedItem,
                    item: item,
                    target: target
                )
            {
                guard runtime.inventory.count(of: item, in: runtime.player) > 0 else {
                    return .failed("\(name) is not carried")
                }
                guard coordinator.world.applyPlacedPoison(item, on: target.key) else {
                    return .failed("the poison did not land on \(target.key)")
                }
                try runtime.inventory.remove(item, count: 1, from: runtime.player)
                return .poisoned(item: name, chance: Int(chance))
            }
            try runtime.inventory.transfer(item, count: count, from: runtime.player, to: target)
            coordinator.gearRoutine.itemsMoved(
                [item], from: runtime.player, to: target, wornBefore: []
            )
        } catch {
            return .failed(String(describing: error))
        }
        return .placed(item: name, chance: Int(chance))
    }

    /// One take from `target`'s pocket. `roll` is a whole number from 0 to 99; a roll
    /// below the chance succeeds.
    @discardableResult
    public func pickpocket(
        _ item: FormID, count: Int32 = 1, named name: String, from target: InventoryHolder,
        roll: Float
    ) -> PickpocketOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        if
            runtime.inventory.inventory(of: target).equipped.contains(item),
            !pickpocketPerkAllows(.canPickpocketEquippedItem, item: item, target: target)
        {
            return .equipped(name)
        }
        let chance = pickpocketChance((item, count), move: .take, target: target)
        guard roll < chance else {
            return caught(by: target, item: name, chance: chance, runtime: runtime)
        }
        let worn = runtime.inventory.inventory(of: target).equipped
        do {
            try runtime.inventory.transfer(
                item, count: count, from: target, to: runtime.player,
                owners: .stolen(from: target.actorBase.map { ItemOwner(form: $0, rank: nil) })
            )
            coordinator.gearRoutine.itemsMoved(
                [item], from: target, to: runtime.player, wornBefore: worn
            )
        } catch {
            return .failed(String(describing: error))
        }
        let value = runtime.inventory.baselines.items.gameValue(of: item)
        let isGold = item == runtime.inventory.goldFormID
        coordinator.skillUses?.reportSkillUse(SkillUseEvent(
            actor: .player, action: .pickpocket,
            amount: coordinator.pickpocketSettings.skillUse(
                stackValue: Float(isGold ? count : value * count)
            )
        ))
        coordinator.storyEvents?.reportStoryEvent(.addItem(
            item, from: target.key,
            owner: runtime.crime?.storyActor(sharingBaseOf: target.key) ?? target.key,
            how: .pickpocket
        ))
        return .took(item: name, chance: Int(chance))
    }
}

nonisolated extension PickpocketOutcome {
    public var text: String {
        switch self {
        case let .took(item, chance): "Pickpocketed \(item) (\(chance)% chance)."
        case let .placed(item, chance): "Placed \(item) (\(chance)% chance)."
        case let .poisoned(item, chance): "Poisoned the target with \(item) (\(chance)% chance)."
        case let .caught(item, chance, bounty):
            "Caught taking \(item) (\(chance)% chance); bounty \(bounty)."
        case let .equipped(item): "\(item) is equipped and cannot be taken."
        case let .failed(reason): "Pickpocket refused: \(reason)"
        case .unavailable: InventoryCore.noRuntimeText
        }
    }
}
