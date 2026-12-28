// Harvest and crafting actions of the inventory domain. The rules live in
// `WorldItemRuntime+Harvest` and `CraftingSession`. See docs/skyrim/items/crafting.md.

import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
public import OpenSkyWorldInterface
import OpenSkyWorldState

extension InventoryCoordinator.CraftingBench {
    // MARK: - Harvest

    /// `interaction` with its runtime prompt: the game's verb, a lock's level or Empty, and
    /// a perk's activate label, which replaces it all.
    public func labelled(_ interaction: PlacedInteraction) -> PlacedInteraction {
        var context = ActivationPromptContext(
            isBook: coordinator.world.isBook(interaction.base),
            isTheft: coordinator.runtime?.isTheft(interaction) ?? false,
            isPlayerSneaking: coordinator.world.isPlayerSneaking,
            isOpen: coordinator.runtime?.isOpen(interaction) ?? false,
            ownerName: coordinator.world.shownOwner(of: interaction),
            displayName: temperedName(of: interaction)
        )
        if interaction.action == .take, let runtime = coordinator.runtime {
            let items = runtime.inventory.baselines.items
            context.isSpellTome = items.teachesSpell(interaction.base) != nil
            context.stackCount = runtime.stackCount(of: interaction)
        }
        let verb = ActivationPrompt.labelled(
            interaction,
            context: context,
            texts: coordinator.texts.activation
        )
        var labelled = coordinator.locks.labelled(
            coordinator.runtime?.labelled(verb) ?? verb, isTheft: context.isTheft
        )
        if coordinator.containerTrade.showsEmpty(interaction) {
            labelled.promptDetail = coordinator.texts.activation[.empty]
        }
        guard let label = coordinator.world.perkActivateLabel(for: interaction.reference) else {
            return labelled
        }
        labelled.fixedPrompt = label
        return labelled
    }

    /// A lying item's quest name, with the quality word when it is tempered; nil when
    /// it shows its own name.
    private func temperedName(of interaction: PlacedInteraction) -> String? {
        let name = coordinator.world.questDisplayName(of: interaction)
        let level = coordinator.runtime?.temperLevel(of: interaction) ?? 0
        guard level > 0 else { return name }
        return coordinator.itemCards.tempered(
            name ?? interaction.name, item: interaction.base, level: level
        )
    }

    /// Refreshes the prompt, which now reads as harvested.
    public func harvest(_ interaction: PlacedInteraction) -> InventoryResult<ItemActionOutcome> {
        guard let runtime = coordinator.runtime else { return InventoryResult(.unavailable) }
        do {
            let outcome = try runtime.harvest(
                interaction, at: harvestMoment, count: harvestCount(of: interaction)
            )
            let stats = CraftingStats.harvestStats(
                of: outcome.granted, items: runtime.inventory.baselines.items
            )
            for stat in stats {
                runtime.store.incrementMiscStat(stat.name, by: stat.count)
            }
            let sounds = runtime.inventory.baselines.items.soundDefaults
            if outcome.granted.isEmpty, let failed = sounds.harvestFailed {
                coordinator.world.playItemSound(failed, at: interaction.position)
            }
            let items = outcome.granted.map { "\($0.count) × \(coordinator.name(of: $0.item))" }
            return InventoryResult(
                coordinator.note(.harvested(plant: interaction.name, items: items)),
                commands: [.refreshInteractionTarget]
            )
        } catch {
            return InventoryResult(coordinator.note(.failed(
                action: "Harvest",
                reason: String(describing: error)
            )))
        }
    }

    /// The day and the season of a harvest now.
    var harvestMoment: HarvestMoment {
        HarvestMoment(
            day: coordinator.world.gameDaysPassed,
            season: coordinator.world.gameMonth.flatMap(HarvestSeason.init(month:))
        )
    }

    /// Green Thumb sets Mod Ingredients Harvested to 2, with the produce bound as the item.
    func harvestCount(of interaction: PlacedInteraction) -> Int32 {
        let produce = interaction.produce?.ingredient
        let subject = coordinator.runtime?.inventory.baselines.items.conditionSubject(of: produce)
        let value = coordinator.world.perkModified(
            1,
            at: .modIngredientsHarvested,
            on: .player,
            subjects: PerkEvaluationSubjects(owner: .player).binding(.item, to: subject),
            seams: ConditionContext()
        )
        return value.isFinite ? Int32(clamping: Int(max(1, value.rounded(.down)))) : 1
    }

    public func harvestInteractionTarget() -> InventoryResult<ItemActionOutcome> {
        guard let interaction = coordinator.world.crosshairInteraction else {
            return InventoryResult(coordinator.note(.nothingUnderCrosshair(verb: "harvest")))
        }
        return harvest(interaction)
    }

    // MARK: - Crafting

    /// Opens a session for a station activation, replacing any open one.
    @discardableResult
    public func openCraftingSession(_ event: CraftingActivationEvent) -> CraftingActionOutcome {
        guard let runtime = coordinator.runtime else { return noteCraft(.unavailable) }
        guard let craftingCatalog = coordinator.craftingCatalog
        else { return noteCraft(.noRecipeData) }
        coordinator.crafting = CraftingSession(
            event: event,
            catalog: craftingCatalog,
            inventory: runtime.inventory,
            player: runtime.player,
            conditions: coordinator.recipeConditions,
            skills: coordinator.skillUses,
            skillUse: coordinator.craftingSkillUse
        )
        coordinator.alchemySelection = coordinator.crafting?.station.brews == true ? [] : nil
        if coordinator.alchemySelection != nil {
            let carried = coordinator.alchemyLab.alchemyIngredients.count
            return noteCraft(.openedLab(event.interaction.name, ingredients: carried))
        }
        let count = coordinator.crafting?.recipes.count ?? 0
        return noteCraft(.opened(station: event.interaction.name, recipes: count))
    }

    @discardableResult
    public func craft(_ recipe: ResolvedFormID) -> CraftingActionOutcome {
        guard let crafting = coordinator.crafting else { return noteCraft(.notOpen) }
        do {
            let outcome = try crafting.craft(recipe)
            if let runtime = coordinator.runtime {
                CraftingStats.count(
                    outcome,
                    items: runtime.inventory.baselines.items,
                    in: runtime.store
                )
            }
            if let step = outcome.improved {
                let from = coordinator.craftingReadout.qualityName(
                    step.from,
                    of: outcome.created.item
                )
                let to = coordinator.craftingReadout.qualityName(step.to, of: outcome.created.item)
                let item = coordinator.name(of: outcome.created.item)
                return noteCraft(.improved(item: item, from: from, to: to))
            }
            coordinator.storyEvents?.reportStoryEvent(.craft(
                actor: .player,
                workbench: coordinator.runtime?.references?
                    .referenceEntry(formID: crafting.interaction.reference)?.key,
                location: nil,
                created: outcome.created.item
            ))
            return noteCraft(.crafted(
                count: outcome.created.count, item: coordinator.name(of: outcome.created.item)
            ))
        } catch {
            if
                let error = error as? CraftingError,
                let refusal = CraftingRefusal.text(for: error, improving: crafting.station.improves)
            {
                return noteCraft(.refused(refusal))
            }
            return noteCraft(.craftFailed(reason: String(describing: error)))
        }
    }

    @discardableResult
    public func closeCraftingSession() -> CraftingActionOutcome {
        guard coordinator.crafting != nil else { return noteCraft(.notOpen) }
        coordinator.crafting = nil
        coordinator.alchemySelection = nil
        return noteCraft(.closed)
    }

    @discardableResult
    private func noteCraft(_ outcome: CraftingActionOutcome) -> CraftingActionOutcome {
        coordinator.lastCraft = outcome
        return outcome
    }
}
