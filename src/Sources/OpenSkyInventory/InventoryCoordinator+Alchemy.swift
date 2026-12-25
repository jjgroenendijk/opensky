// Alchemy: choose two or three carried ingredients at a lab, see what they make, and
// brew it. Eating an ingredient teaches its first effect. The rules live in
// `AlchemyRules`. See docs/skyrim/items/alchemy.md.

import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyWorldState

/// What the chosen ingredients would make.
nonisolated struct AlchemyPreview: Equatable, Sendable {
    /// Nil when the ingredients share no effect.
    let name: String?
    let value: Int32
    /// One line per effect: name, magnitude, and duration.
    let effects: [String]

    var text: String {
        guard let name else { return "No shared effect: the brew fails." }
        return "Makes \(name), worth \(value) gold: \(effects.joined(separator: "; "))."
    }
}

extension InventoryCoordinator.AlchemyLab {
    /// The Alchemy skill's actor-value index.
    static let alchemySkill: Int32 = 16
    public static let alchemyIngredientLimit = 3

    public var createdPotions: CreatedPotionState {
        coordinator.runtime?.store
            .component(CreatedPotionState.self, for: .player) ?? CreatedPotionState()
    }

    public var ingredientKnowledge: IngredientKnowledgeState {
        coordinator.runtime?.store.component(IngredientKnowledgeState.self, for: .player)
            ?? IngredientKnowledgeState()
    }

    /// Puts the brewed potions of the running game in the item index. Call it after a
    /// save is loaded, because no plugin holds them.
    public func registerCreatedPotions() {
        guard let items = coordinator.runtime?.inventory.baselines.items else { return }
        items.removeCreatedPotions()
        for potion in createdPotions.potions {
            items.registerCreated(potion.ingestible)
        }
    }

    // MARK: - Lab

    /// Every carried ingredient, by name.
    public var alchemyIngredients: [AlchemyIngredientReadout] {
        guard let runtime = coordinator.runtime else { return [] }
        let items = runtime.inventory.baselines.items
        let knowledge = ingredientKnowledge
        let chosen = coordinator.alchemySelection ?? []
        return runtime.inventory.inventory(of: runtime.player).stacks
            .reduce(into: [FormID: Int32]()) { $0[$1.item, default: 0] += $1.count }
            .compactMap { item, count -> AlchemyIngredientReadout? in
                guard let ingredient = items.ingredients[item.rawValue] else { return nil }
                var readout = AlchemyIngredientReadout(
                    id: item,
                    name: coordinator.name(of: item),
                    count: count,
                    effects: ingredient.effects.indices.map { index in
                        knowledge.knows(index, of: item)
                            ? effectName(ingredient.effects[index].effect) : nil
                    },
                    isChosen: chosen.contains(item)
                )
                readout.place = chosen.firstIndex(of: item)
                return readout
            }
            .sorted { $0.name < $1.name }
    }

    /// Adds `item` to the chosen ingredients, or takes it out when already chosen.
    @discardableResult
    public func toggleAlchemyIngredient(_ item: FormID) -> AlchemyActionOutcome {
        guard let runtime = coordinator.runtime else { return noteAlchemy(.unavailable) }
        guard var chosen = coordinator.alchemySelection else { return noteAlchemy(.noLab) }
        let itemName = coordinator.name(of: item)
        if let index = chosen.firstIndex(of: item) {
            chosen.remove(at: index)
            coordinator.alchemySelection = chosen
            return noteAlchemy(.dropped(itemName, preview: previewText))
        }
        guard runtime.inventory.baselines.items.ingredients[item.rawValue] != nil else {
            return noteAlchemy(.notAnIngredient(itemName))
        }
        guard runtime.inventory.count(of: item, in: runtime.player) > 0 else {
            return noteAlchemy(.noneCarried(itemName))
        }
        guard chosen.count < Self.alchemyIngredientLimit else {
            return noteAlchemy(.tooMany(limit: Self.alchemyIngredientLimit))
        }
        chosen.append(item)
        coordinator.alchemySelection = chosen
        return noteAlchemy(.picked(itemName, preview: previewText))
    }

    /// What the chosen ingredients make now. Nil with fewer than two chosen.
    var alchemyPreview: AlchemyPreview? {
        guard let chosen = coordinator.alchemySelection, chosen.count >= 2 else { return nil }
        guard let brew = brew(chosen) else {
            return AlchemyPreview(name: nil, value: 0, effects: [])
        }
        return AlchemyPreview(
            name: brewName(brew),
            value: brew.value,
            effects: brew.effects.map { effect in
                "\(effectName(effect.result.effect)) \(Int(effect.result.magnitude))"
                    + " for \(effect.result.duration) s"
            }
        )
    }

    /// The card of the potion the chosen ingredients make, or nil when they make none.
    public var potionCard: InventoryItemCard? {
        guard
            let chosen = coordinator.alchemySelection, chosen.count >= 2,
            let brew = brew(chosen), let name = brewName(brew),
            let effects = alchemyPreview?.effects else { return nil }
        return InventoryItemCard(
            layout: .potion, name: name, kind: brew.isPoison ? "Poison" : "Potion",
            value: brew.value,
            weight: brewTemplate(of: brew)?.itemValue.weight ?? CreatedPotion.weight,
            effects: effects
        )
    }

    /// The record whose model the potion of the chosen ingredients has.
    public var potionModelItem: FormID? {
        guard
            let chosen = coordinator.alchemySelection, chosen.count >= 2,
            let brew = brew(chosen), brew.primary != nil
        else { return nil }
        return brewTemplate(of: brew)?.formID
    }

    private func brewTemplate(of brew: AlchemyBrew) -> Ingestible? {
        coordinator.runtime?.inventory.baselines.items.brewTemplate(isPoison: brew.isPoison)
    }

    private var previewText: String {
        alchemyPreview?.text ?? AlchemyActionOutcome.needsTwo.text
    }

    /// Uses one of each chosen ingredient. A brew with no shared effect still uses
    /// them up and gives the failed skill use.
    @discardableResult
    public func brewChosenIngredients() -> AlchemyActionOutcome {
        guard let runtime = coordinator.runtime else { return noteAlchemy(.unavailable) }
        guard let chosen = coordinator.alchemySelection else { return noteAlchemy(.noLab) }
        guard chosen.count >= 2 else { return noteAlchemy(.needsTwo) }
        let consumed = chosen.map { InventoryStack(item: $0, count: 1) }
        guard let brew = brew(chosen), let strongest = brew.primary else {
            do {
                try runtime.inventory.apply(
                    removing: consumed, adding: [], on: runtime.player, usingUp: true
                )
            } catch {
                return noteAlchemy(.brewFailed(reason: String(describing: error)))
            }
            keepCarried(chosen)
            reportAlchemySkillUse(coordinator.alchemySettings.failedSkillUse)
            return noteAlchemy(.failed(coordinator.alchemyTexts.failed))
        }
        do {
            return try noteAlchemy(make(brew, named: strongest, from: chosen, runtime))
        } catch {
            return noteAlchemy(.brewFailed(reason: String(describing: error)))
        }
    }

    /// The steps of a successful brew in the game's order
    /// (docs/skyrim/items/alchemy.md#the-order-of-a-brew).
    private func make(
        _ brew: AlchemyBrew, named strongest: AlchemyBrewedEffect, from chosen: [FormID],
        _ runtime: WorldItemRuntime
    ) throws -> AlchemyActionOutcome {
        let consumed = chosen.map { InventoryStack(item: $0, count: 1) }
        // An ingredient that is gone stops the brew before the potion is given.
        _ = try consumed.reduce(runtime.inventory.inventory(of: runtime.player)) {
            try $0.removing($1.item, count: $1.count, owner: runtime.player.key)
        }
        let (state, potion) = createdPotions.adding(
            name: coordinator.alchemyTexts.name(
                isPoison: brew.isPoison, effect: effectName(strongest.result.effect)
            ),
            isPoison: brew.isPoison,
            value: brew.value,
            effects: brew.createdEffects
        )
        let count = potionsCreated(of: potion)
        let discovered = newEffectNames(brew.learned)
        runtime.inventory.baselines.items.registerCreated(potion.ingestible)
        if count > 0 {
            try runtime.inventory.add(potion.id, count: count, to: runtime.player)
        }
        runtime.store.set(state, for: .player)
        reportAlchemySkillUse(brew.skillUse)
        runtime.store.incrementMiscStat(CraftingStats.brewStat(isPoison: brew.isPoison))
        try runtime.inventory.apply(
            removing: consumed, adding: [], on: runtime.player, usingUp: true
        )
        learn(brew.learned)
        keepCarried(chosen)
        return .brewed(
            count: count, item: potion.name, value: potion.value, discovered: discovered
        )
    }

    // MARK: - Learning

    /// Eating teaches the first effect, or more with Experimenter (Mod Initial
    /// Ingredient Effects Learned).
    @discardableResult
    public func learnEatenIngredient(_ item: FormID) -> AlchemyActionOutcome {
        guard
            let ingredient = coordinator.runtime?.inventory.baselines.items
                .ingredients[item.rawValue]
        else {
            return noteAlchemy(.notAnIngredient(coordinator.name(of: item)))
        }
        let count = coordinator.world.perkModified(
            1,
            at: .modInitialIngredientEffectsLearned,
            on: .player,
            subjects: PerkEvaluationSubjects(owner: .player),
            seams: ConditionContext()
        )
        let learnt = count.isFinite ? max(1, Int(count.rounded(.down))) : 1
        let before = Set(ingredientKnowledge.knownIndices(of: item))
        let indices = Array(ingredient.effects.indices.prefix(learnt))
        learn([item: indices])
        let names = indices.filter { !before.contains($0) }
            .map { effectName(ingredient.effects[$0].effect) }
        return noteAlchemy(.learned(ingredient: coordinator.name(of: item), effects: names))
    }

    /// The names of the effects in `learned` the player does not know yet.
    private func newEffectNames(_ learned: [FormID: [Int]]) -> [String] {
        let ingredients = coordinator.runtime?.inventory.baselines.items.ingredients
        let names = learned.sorted { $0.key.rawValue < $1.key.rawValue }.flatMap { item, indices in
            let known = Set(ingredientKnowledge.knownIndices(of: item))
            let effects = ingredients?[item.rawValue]?.effects ?? []
            return indices.filter { !known.contains($0) && effects.indices.contains($0) }
                .map { effectName(effects[$0].effect) }
        }
        var seen: Set<String> = []
        return names.filter { seen.insert($0).inserted }
    }

    /// The game's notice for `outcome`: the brew in `sCreated` words, or the readout line.
    public func notice(of outcome: AlchemyActionOutcome) -> String {
        guard case let .brewed(count, item, _, discovered) = outcome else { return outcome.text }
        return coordinator.alchemyTexts.brewText(count: count, name: item, discovered: discovered)
    }

    /// The HUD notices of an eaten ingredient's new effects.
    public func eatingNotices(of outcome: AlchemyActionOutcome) -> [String] {
        guard case let .learned(ingredient, effects) = outcome else { return [] }
        return coordinator.alchemyTexts.eatingNotices(ingredient: ingredient, effects: effects)
    }

    func learn(_ learned: [FormID: [Int]]) {
        guard let runtime = coordinator.runtime, !learned.isEmpty else { return }
        var knowledge = ingredientKnowledge
        for (ingredient, indices) in learned {
            knowledge = knowledge.learning(indices, of: ingredient)
        }
        runtime.store.set(knowledge, for: .player)
    }

    // MARK: - Rules glue

    func brew(_ chosen: [FormID]) -> AlchemyBrew? {
        guard
            let items = coordinator.runtime?.inventory.baselines.items,
            let store = coordinator.magicEffects
        else {
            return nil
        }
        let plugin = coordinator.magicItemPlugin
        let ingredients = chosen.compactMap { item in
            items.ingredients[item.rawValue].map {
                AlchemyIngredient(id: item, effects: $0.effects)
            }
        }
        let skill = coordinator.recipeConditions?.skillLevel(at: Self.alchemySkill) ?? 0
        return AlchemyRules.brew(
            ingredients,
            resolve: { store.resolve($0, fromPlugin: plugin) },
            power: AlchemyRules.powerFactor(skill: skill, settings: coordinator.alchemySettings),
            perks: alchemyPerks
        )
    }

    private var alchemyPerks: AlchemyPerks {
        let world = coordinator.world
        return AlchemyPerks(
            effectiveness: { effect, isPoison in
                var seams = ConditionContext()
                seams.alchemy = AlchemyConditionResolution(isPoison: isPoison, effect: effect)
                let value = world.perkModified(
                    1,
                    at: .modAlchemyEffectiveness,
                    on: .player,
                    subjects: PerkEvaluationSubjects(owner: .player),
                    seams: seams
                )
                return value.isFinite ? max(0, value) : 1
            },
            purifies: world.perkModified(
                0,
                at: .purifyAlchemyIngredients,
                on: .player,
                subjects: PerkEvaluationSubjects(owner: .player),
                seams: ConditionContext()
            ) > 0
        )
    }

    private func brewName(_ brew: AlchemyBrew) -> String? {
        brew.primary.map {
            coordinator.alchemyTexts.name(
                isPoison: brew.isPoison,
                effect: effectName($0.result.effect)
            )
        }
    }

    /// Mod Potions Created, with the made potion bound as the item. Halves round up.
    private func potionsCreated(of potion: CreatedPotion) -> Int32 {
        let subject = coordinator.runtime?.inventory.baselines.items.conditionSubject(of: potion.id)
        let value = coordinator.world.perkModified(
            1,
            at: .modPotionsCreated,
            on: .player,
            subjects: PerkEvaluationSubjects(owner: .player).binding(.item, to: subject),
            seams: ConditionContext()
        )
        return value.isFinite ? Int32(clamping: Int(max(0, (value + 0.5).rounded(.down)))) : 1
    }

    /// The MGEF's display name in the load order's language.
    func effectName(_ effect: FormID) -> String {
        guard let resolved = coordinator.magicEffects?.resolve(
            effect,
            fromPlugin: coordinator.magicItemPlugin
        ) else {
            return effect.description
        }
        return coordinator.world.magicEffectName(resolved)
    }

    /// Keeps chosen only the ingredients the player still carries.
    private func keepCarried(_ chosen: [FormID]) {
        guard let runtime = coordinator.runtime else { return }
        coordinator.alchemySelection = chosen.filter {
            runtime.inventory.count(of: $0, in: runtime.player) > 0
        }
    }

    private func reportAlchemySkillUse(_ amount: Float) {
        guard amount > 0, let skillUses = coordinator.skillUses else { return }
        _ = skillUses.reportSkillUse(SkillUseEvent(
            actor: .player, action: .craft(skill: Self.alchemySkill), amount: amount
        ))
    }

    @discardableResult
    func noteAlchemy(_ outcome: AlchemyActionOutcome) -> AlchemyActionOutcome {
        coordinator.lastAlchemy = outcome
        return outcome
    }
}

// MARK: - Scripts

extension InventoryCoordinator.AlchemyLab {
    /// `Ingredient.LearnEffect` and `LearnAllEffects`: nil `indices` teaches every effect.
    /// False when `item` is no ingredient.
    @discardableResult
    public func learnIngredientEffects(_ item: FormID, indices: [Int]?) -> Bool {
        guard
            let ingredient = coordinator.runtime?.inventory.baselines.items
                .ingredients[item.rawValue]
        else {
            return false
        }
        let all = Array(ingredient.effects.indices)
        learn([item: indices.map { $0.filter(all.contains) } ?? all])
        return true
    }

    /// `Ingredient.LearnNextEffect`: the index learnt, -1 when every effect is known,
    /// nil when `item` is no ingredient.
    public func learnNextIngredientEffect(_ item: FormID) -> Int? {
        guard
            let ingredient = coordinator.runtime?.inventory.baselines.items
                .ingredients[item.rawValue]
        else {
            return nil
        }
        let knowledge = ingredientKnowledge
        guard
            let next = ingredient.effects.indices.first(where: {
                !knowledge.knows($0, of: item)
            }) else { return -1 }
        learn([item: [next]])
        return next
    }

    /// `IsHostile` on a potion or an ingredient: a potion by its Poison flag, an
    /// ingredient by its costliest effect, as a brew decides. Nil for anything else.
    public func isHostileItem(_ item: FormID) -> Bool? {
        guard let items = coordinator.runtime?.inventory.baselines.items else { return nil }
        if let potion = items.ingestibles[item.rawValue] {
            return potion.flags.contains(.poison)
        }
        guard
            let ingredient = items.ingredients[item.rawValue],
            let store = coordinator.magicEffects
        else {
            return nil
        }
        let plugin = coordinator.magicItemPlugin
        let costliest = ingredient.effects.compactMap { entry -> (Float, Bool)? in
            store.resolve(entry.effect, fromPlugin: plugin).map { effect in
                let result = AlchemyRules.scaled(entry, effect, power: 1)
                return (AlchemyRules.cost(of: result, effect), AlchemyRules.isHostile(effect))
            }
        }.max { $0.0 < $1.0 }
        return costliest?.1 ?? false
    }
}
