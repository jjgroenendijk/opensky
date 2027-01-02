// The magic frame step: effects, casting and the commands they leave for the app.

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyWorldState

extension MagicCoordinator.FrameStep {
    /// How long a button held since the hands were away waits before it casts by itself.
    static let heldPressCastSeconds: Float = 1.5

    /// A press while the hands are away only draws them. The hand stays still until the
    /// button is let go, or was held for `heldPressCastSeconds`
    /// (docs/skyrim/combat/attack-input.md).
    /// Unknown draw state, as in a test without melee, never holds a press.
    func holdingSheathedPresses(_ intent: CastingIntent, weaponsDrawn: Bool?) -> CastingIntent {
        var held = intent
        for hand in SpellHand.allCases {
            if !intent.isHeld(hand) {
                coordinator.castingState.sheathedPress[hand] = nil
            } else if
                weaponsDrawn == false,
                !(coordinator.caster?.phase(of: hand).isCasting ?? false),
                coordinator.castingState.sheathedPress[hand] == nil
            {
                coordinator.castingState.sheathedPress[hand] = 0
            }
            guard let seconds = coordinator.castingState.sheathedPress[hand] else { continue }
            if
                seconds >= Self.heldPressCastSeconds, weaponsDrawn != false,
                coordinator.itemUse.hasReadiedSpell(in: hand)
                || coordinator.heldStaves.heldStaff(of: .player, in: hand) != nil
            {
                coordinator.castingState.sheathedPress[hand] = nil
                continue
            }
            coordinator.castingState.sheathedPress[hand] = seconds + max(0, intent.deltaTime)
            switch hand {
            case .left: held.leftHeld = false
            case .right: held.rightHeld = false
            }
        }
        return held
    }

    /// A hand pressed while the player shouts does not begin its cast, and a new press
    /// says why. A cast already running is left to finish.
    func refusingCastsDuringShout(_ intent: CastingIntent) -> CastingIntent {
        var refused = intent
        let shouting = !coordinator.shoutMachine.isIdle
        for hand in SpellHand.allCases {
            let pressed = intent.isHeld(hand)
            defer {
                if pressed {
                    coordinator.castingState.castPressed.insert(hand)
                } else {
                    coordinator.castingState.castPressed.remove(hand)
                }
            }
            guard
                shouting, pressed, coordinator.itemUse.hasReadiedSpell(in: hand),
                !(coordinator.caster?.phase(of: hand).isCasting ?? false)
            else { continue }
            if !coordinator.castingState.castPressed.contains(hand) {
                coordinator.pendingCommands
                    .append(.notice(coordinator.texts.castNotices[.castWhileShouting]))
            }
            switch hand {
            case .left: refused.leftHeld = false
            case .right: refused.rightHeld = false
            }
        }
        return refused
    }
}

extension MagicCoordinator.FrameStep {
    /// Whole effect steps for the delta this frame simulated, over the player
    /// and the resident actors. A menu-paused frame delivers delta 0.
    public func advanceEffects(delta: Float) -> [MagicCommand] {
        coordinator.playerHands.settle()
        coordinator.summonCommands.endEffectsOfDeparted()
        guard var runtime = coordinator.effects else { return takeCommands() }
        let holders = coordinator.world.regeneratingHolders()
        let scales = coordinator.slowTimeClock.timeScales
        if scales.isSlowed {
            // The player's effects run on the player's clock, so Slow Time ends on time.
            let split = Dictionary(grouping: holders) { $0.key == .player }
            runtime.advance(
                delta: delta,
                accumulator: &coordinator.accumulator,
                over: split[false] ?? []
            )
            runtime.advance(
                delta: delta * scales.player / scales.world,
                accumulator: &coordinator.playerAccumulator,
                over: split[true] ?? []
            )
        } else {
            runtime.advance(delta: delta, accumulator: &coordinator.accumulator, over: holders)
            coordinator.playerAccumulator = coordinator.accumulator
        }
        coordinator.effects = runtime
        coordinator.archetypeActions.performWorldActions()
        coordinator.disarms.advance(delta: delta)
        coordinator.carriedSpells.maintainCarriedEffects(delta: delta)
        coordinator.cloakPulses.pulseCloaks(delta: delta)
        coordinator.scriptCasts.advance(delta: delta)
        coordinator.holdEffects.advanceHolds(delta: delta)
        coordinator.worldArchetypeActions.advanceLights(delta: delta)
        return takeCommands()
    }

    /// Runs the effects through `seconds` of real time a rest skipped. The commands
    /// they raise leave with the next frame.
    public func elapseRestTime(seconds: Double) {
        guard var runtime = coordinator.effects else { return }
        runtime.elapse(seconds: seconds, over: coordinator.world.regeneratingHolders())
        coordinator.effects = runtime
        coordinator.archetypeActions.performWorldActions()
    }

    /// Returns and empties what the effects asked of the app. A command raised
    /// outside a frame step, such as by a script, also leaves with the next one.
    public func takeCommands() -> [MagicCommand] {
        defer { coordinator.pendingCommands = [] }
        return coordinator.pendingCommands
    }

    /// The answers leave here and not with the frame's commands: the graph's next update would
    /// already end a cast that got no start event.
    public func hearPlayerGraph(_ events: [String]) -> [String] {
        guard let caster = coordinator.caster, !events.isEmpty else { return [] }
        coordinator.castingCues.hearCastEvents(events, from: .player)
        let waiting = coordinator.pendingCommands
        coordinator.pendingCommands = []
        for hand in SpellHand.allCases {
            coordinator.castingCues.advanceGraphEvents(
                of: CastSlot(caster: .player, hand: hand),
                state: caster.state(of: hand, on: .player), cast: false
            )
        }
        let answers = coordinator.pendingCommands
        coordinator.pendingCommands = waiting
        return answers.compactMap { command in
            guard case let .playerGraphEvent(name) = command else { return nil }
            return name
        }
    }

    /// One frame of casting. A frame in a menu or in free-fly charges nothing
    /// for the player, but NPC casts still advance. `events` are the player graph's.
    public func advanceCasting(
        _ intent: CastingIntent,
        isPlayerControlled: Bool,
        events: [String] = [],
        weaponsDrawn: Bool? = nil
    ) -> [MagicCommand] {
        guard let caster = coordinator.caster else { return takeCommands() }
        let playerIntent = isPlayerControlled
            ? refusingCastsDuringShout(coordinator.castingCues.latched(
                coordinator.castingCues.castingWithLeftHand(
                    holdingSheathedPresses(intent, weaponsDrawn: weaponsDrawn)
                ), events: events
            )) : .still
        caster.acceptFrame(playerIntent, on: .player)
        for failure in caster.takePlayerFailures() {
            let text = coordinator.texts.castNotices[CastNoticeText.notice(for: failure) ?? .ok]
            if !text.isEmpty {
                coordinator.pendingCommands.append(.notice(text))
            }
        }
        advanceActorCasts(delta: intent.deltaTime)
        for key in caster.refusedHolds {
            coordinator.runePlacement.playFailSound(shout: false, on: key)
        }
        caster.refusedHolds = []
        coordinator.runePlacement.advanceRunes(delta: intent.deltaTime)
        coordinator.summonCommands.advanceCommanded(delta: intent.deltaTime)
        coordinator.castingCues.advanceCastingCues(weaponsDrawn: weaponsDrawn)
        coordinator.runePlacement.checkCastPlace(delta: intent.deltaTime)
        coordinator.weaponEnchantments.advanceEquipSlots(playerWeaponsDrawn: weaponsDrawn)
        return takeCommands()
    }

    /// Every NPC cast in flight, charged on the player's clock.
    func advanceActorCasts(delta: Float) {
        guard let caster = coordinator.caster, delta > 0 else { return }
        for key in caster.castingActors where key != .player {
            guard let holder = coordinator.world.actorValueHolder(for: key) else { continue }
            caster.advance(delta: delta, on: holder)
        }
        coordinator.advanceNPCReleases()
    }

    /// Takes the world actions the runtime queued, leaving none.
    func takeWorldActions() -> [MagicWorldAction] {
        guard var runtime = coordinator.effects, !runtime.worldActions.isEmpty else { return [] }
        let actions = runtime.worldActions
        runtime.worldActions = []
        coordinator.effects = runtime
        return actions
    }

    /// Takes the actors a hostile effect started on, leaving none.
    func takePained() -> [ReferenceKey] {
        guard var runtime = coordinator.effects, !runtime.pained.isEmpty else { return [] }
        let pained = runtime.pained
        runtime.pained = []
        coordinator.effects = runtime
        return pained
    }

    /// Takes the health the healing effects gave back, leaving none.
    func takeHealing() -> [MagicHealingUse] {
        guard var runtime = coordinator.effects, !runtime.healing.isEmpty else { return [] }
        let healing = runtime.healing
        runtime.healing = []
        coordinator.effects = runtime
        return healing
    }

    /// Takes the hit events of the entries that landed, leaving none.
    func takeEffectHits() -> [EffectHitNote] {
        guard var runtime = coordinator.effects, !runtime.effectHits.isEmpty else { return [] }
        let hits = runtime.effectHits
        runtime.effectHits = []
        coordinator.effects = runtime
        return hits
    }

    /// Takes the actors a calm from around its caster reached, leaving none.
    func takeCalmedAround() -> [ReferenceKey] {
        guard var runtime = coordinator.effects, !runtime.calmedAround.isEmpty else { return [] }
        let calmed = runtime.calmedAround
        runtime.calmedAround = []
        coordinator.effects = runtime
        return calmed
    }
}
