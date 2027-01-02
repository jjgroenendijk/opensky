// The session half of the archetypes: wires the runtime's lookups, carries out
// the world actions it queues, pulses cloaks, and answers the influence the
// combat loop reads. See docs/skyrim/magic/archetypes.md.

import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyProgressionInterface

extension MagicCoordinator.ArchetypeActions {
    /// The behaviour `key`'s running effects force on it.
    public func influence(of key: ReferenceKey) -> ActorMagicInfluence {
        guard
            let effects = coordinator.effects,
            let holder = coordinator.world.actorValueHolder(for: key) else { return .none }
        var influence = effects.influence(on: holder)
        if isGrabbed(key) {
            influence.isParalysed = true
        }
        influence.isArriving = coordinator.arrivalClips.holds(key)
        return influence
    }

    public func isGrabbed(_ key: ReferenceKey) -> Bool {
        coordinator.holdEffects.isGrabbed(key)
    }

    public func isHeldUpright(_ key: ReferenceKey) -> Bool {
        coordinator.holds.contains { $0.isUpright && $0.held.contains(MagicHeldObject(key)) }
    }

    public func invisibilityEffects(on key: ReferenceKey) -> [UInt64: Bool] {
        guard
            let effects = coordinator.effects,
            let holder = coordinator.world.actorValueHolder(for: key) else { return [:] }
        return effects.active(on: holder).reduce(into: [:]) { found, effect in
            guard
                effects.rule(of: effect)
                == .heldFlag(actorValue: MagicArchetypeRule.invisibilityActorValue)
            else { return }
            found[effect.sequence] = !effect.isSuspended
        }
    }

    /// Ends `key`'s Invisibility and Etherealize, because it acted. Returns how many ended.
    @discardableResult
    public func breakConcealment(of key: ReferenceKey) -> Int {
        guard let holder = coordinator.world.actorValueHolder(for: key) else { return 0 }
        return coordinator.withEffects { $0.breakConcealment(on: holder) } ?? 0
    }

    @discardableResult
    public func endCalm(of key: ReferenceKey) -> Int {
        guard let holder = coordinator.world.actorValueHolder(for: key) else { return 0 }
        return coordinator.withEffects { $0.endCalm(on: holder) } ?? 0
    }

    // MARK: - World actions

    /// Carries out every world action the runtime queued, oldest first.
    func performWorldActions() {
        for action in coordinator.frameStep.takeWorldActions() {
            perform(action)
        }
        showWoken()
        for hit in coordinator.frameStep.takeEffectHits() {
            coordinator.world.reportEffectHit(hit)
        }
        for key in coordinator.frameStep.takePained() {
            coordinator.pendingCommands.append(.pain(key))
        }
        // UESP "Skyrim:Pickpocket": Harmony makes its targets "forget" a catch, but
        // "this does not work with other Pacify spells". Harmony is the vanilla calm
        // cast from self over an area; Pacify and Calm are aimed.
        for key in coordinator.frameStep.takeCalmedAround() {
            coordinator.world.forgetPickpocketCatch(of: key)
        }
        for use in coordinator.frameStep.takeHealing() where teaches(use) {
            coordinator.world.reportSkillUse(SkillUseEvent(
                actor: use.caster, action: .spellEffect(skill: use.skill), amount: use.amount
            ))
        }
    }

    private func teaches(_ use: MagicHealingUse) -> Bool {
        coordinator.caster?.spellbook.record(use.source.record)?.teachesSkills == true
    }

    private func perform(_ action: MagicWorldAction) {
        switch (action.archetype, action.phase) {
        case (.stagger, .began):
            coordinator.pendingCommands.append(.stagger(
                action.target.key,
                magnitude: action.magnitude
            ))
        case (.spawnHazard, .began):
            guard let hazard = coordinator.associatedItem(of: action.effect) else { return }
            var launch = HazardLaunch(
                creator: action.caster, area: Float(action.area), duration: action.duration
            )
            launch.magnitude = action.magnitude
            launch.maker = action.hazardMaker
            coordinator.pendingCommands.append(.spawnHazard(
                ReferenceKey(resolved: hazard), at: action.target.key, launch: launch
            ))
        case (.spawnHazard, .ended):
            coordinator.pendingCommands.append(.endHazards(action.hazardMaker))
        case (.slowTime, _):
            coordinator.slowTimeClock.note(action)
        case (.boundWeapon, _):
            changeBoundWeapon(action)
        case (.disarm, .began):
            coordinator.disarms.begin(action)
        case (.summon, _), (.reanimate, _):
            coordinator.summonCommands.performCommanding(action)
        case (.telekinesis, .began), (.grabActor, .began), (.guide, .began):
            coordinator.holdEffects.performHold(action)
        case (.telekinesis, .ended), (.grabActor, .ended), (.guide, .ended):
            coordinator.holdEffects.endHold(of: action)
        case (.banish, _), (.commandSummoned, _), (.beastForm, _), (.werewolfFeed, _),
             (.light, _), (.disguise, _):
            coordinator.worldArchetypeActions.performWorldArchetype(action)
        case (.cloak, _), (.soulTrap, _), (.detectLife, _), (.stagger, .ended),
             (.disarm, .ended), (.enhanceWeapon, _):
            break
        }
    }

    private func changeBoundWeapon(_ action: MagicWorldAction) {
        if action.phase == .began {
            conjureBoundWeapon(action)
        } else {
            dismissBoundWeapon(action)
        }
    }

    /// The Bound Weapon's `WEAP` as an inventory FormID.
    private func boundWeapon(of effect: ReferenceKey) -> FormID? {
        guard let item = coordinator.associatedItem(of: effect) else { return nil }
        return coordinator.effects?.effects.loadOrderFormID(item)
    }

    /// "Creates the specified Weapon": adds one and equips it.
    private func conjureBoundWeapon(_ action: MagicWorldAction) {
        guard
            let inventory = coordinator.world.inventory,
            let equipment = coordinator.world.equipment,
            let weapon = boundWeapon(of: action.effect)
        else { return }
        let holder = InventoryHolder(actor: action.target)
        let before = coordinator.playerHands.forms(of: action.target)
        do {
            try inventory.add(weapon, count: 1, to: holder)
            try equipment.equip(weapon, on: holder)
            coordinator.weaponEnchantments.equipmentChanged(on: holder)
            coordinator.playerHands.boundWeaponReplaced(before, on: action.target)
        } catch {
            coordinator.recordEffect(.boundWeaponFailed(reason: String(describing: error)))
        }
    }

    /// "Dispels it when the duration expires": unequips and removes it.
    private func dismissBoundWeapon(_ action: MagicWorldAction) {
        guard
            let inventory = coordinator.world.inventory,
            let weapon = boundWeapon(of: action.effect)
        else { return }
        let holder = InventoryHolder(actor: action.target)
        coordinator.world.equipment?.unequip(weapon, on: holder)
        if inventory.count(of: weapon, in: holder) > 0 {
            do {
                try inventory.remove(weapon, count: 1, from: holder)
            } catch {
                coordinator.recordEffect(.boundWeaponStayed(reason: String(describing: error)))
            }
        }
        coordinator.playerHands.boundWeaponEnded(on: action.target)
        coordinator.weaponEnchantments.equipmentChanged(on: holder)
    }

    // MARK: - Cloaks

    /// True while `holder` runs a cloak, false while its conditions suspend every cloak it
    /// holds, as Shield Charge's do outside a charge, and nil without a cloak.
    public func cloakIsRunning(on holder: ActorValueHolder) -> Bool? {
        guard let runtime = coordinator.effects else { return nil }
        let cloaks = runtime.active(on: holder).filter { runtime.rule(of: $0) == .world(.cloak) }
        guard !cloaks.isEmpty else { return nil }
        return cloaks.contains { !$0.isSuspended }
    }

    public func castStrength(on holder: ActorValueHolder) -> Float {
        guard let runtime = coordinator.effects else { return 0 }
        let cap = runtime.wardCap(of: holder)
        guard cap > 0 else { return 0 }
        let power = runtime.values.value(at: WardPower.actorValue, on: holder) ?? 0
        return power / cap
    }

    // MARK: - Source categories
}

nonisolated extension MagicWorldAction {
    var hazardMaker: HazardMaker {
        HazardMaker(actor: target.key, effect: effect, sequence: sequence)
    }
}

nonisolated extension InventoryHolder {
    /// The inventory of the actor behind `holder`.
    public init(actor holder: ActorValueHolder) {
        let owner: InventoryOwner = switch holder.subject {
        case .player: .player
        case let .actor(base): .actor(base: base)
        case .generated: .generated
        }
        self.init(key: holder.key, owner: owner, cell: holder.cell)
    }
}
