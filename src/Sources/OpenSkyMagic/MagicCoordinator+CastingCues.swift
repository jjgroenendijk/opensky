// The casting hands' sounds and art: each frame compares every hand with the last and
// asks the app to start or stop what the spell's costliest effect names. The rules live
// in `CastingCueRule` and `SpellReleaseLatch`. See docs/skyrim/magic/spellcasting.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

extension MagicCoordinator.CastingCueTracker {
    /// The hold each of the player's hands gets: a released hand waits for its event.
    /// The event also starts a concentration hand that waits for it.
    func latched(_ intent: CastingIntent, events: [String]) -> CastingIntent {
        guard let caster = coordinator.caster else { return intent }
        let playerHasGraph = intent.hasGraph
        // An NPC never starts a cast without a graph, so its spell always has an event to wait for.
        caster.waitsForSpellFire = { $0 != .player || playerHasGraph }
        caster.waitsForBeginCast = caster.waitsForSpellFire
        var latched = intent
        for hand in SpellHand.allCases {
            let fired = firedSpell(in: hand, events: events)
            if fired, let holder = coordinator.world.actorValueHolder(for: .player) {
                caster.fire(hand, on: holder)
            }
            let held = coordinator.castingState.releaseLatch.hold(
                hand,
                state: (intent.isHeld(hand), caster.phase(of: hand)),
                fired: fired,
                hasGraph: intent.hasGraph
            )
            switch hand {
            case .left: latched.leftHeld = held
            case .right: latched.rightHeld = held
            }
        }
        return latched
    }

    /// Starts the charges and breaks off the casts that `actor`'s graph events name.
    func hearCastEvents(_ events: [String], from actor: ReferenceKey) {
        guard
            !events.isEmpty, let caster = coordinator.caster,
            let holder = coordinator.world.actorValueHolder(for: actor)
        else { return }
        for event in events {
            caster.hearGraphEvent(
                event, on: holder,
                isStaggered: coordinator.world.disarmTarget(actor)?.isStaggered == true
            )
        }
    }

    /// Either button casts a spell that fills both hands, with the left hand
    /// (docs/skyrim/magic/casting-graph.md#ritual-spells).
    func castingWithLeftHand(_ intent: CastingIntent) -> CastingIntent {
        guard
            let book = coordinator.caster?.spellbook,
            let spell = readiedSpell(in: .left).flatMap(book.record), book.takesBothHands(spell)
        else { return intent }
        var both = intent
        both.leftHeld = intent.leftHeld || intent.rightHeld
        both.rightHeld = false
        return both
    }

    /// Whether the player's graph raised the spell-fire event of `hand` this frame. A dual
    /// cast fires from the left hand's clips, whichever hand leads.
    private func firedSpell(in hand: SpellHand, events: [String]) -> Bool {
        var names = [SpellFireGraphNames.event(of: hand)]
        if coordinator.caster?.state(of: hand, on: .player).isDualCast == true {
            names.append(SpellFireGraphNames.event(of: hand.other))
        }
        if coordinator.heldStaves.heldStaff(of: .player, in: hand) != nil {
            names.append(SpellFireGraphNames.staff)
        }
        return events.contains { event in
            names.contains { $0.caseInsensitiveCompare(event) == .orderedSame }
        }
    }

    /// What the player's graph hears as `bWantCastLeft` or `bWantCastRight`: a hand
    /// whose release waits no longer wants to cast, so the graph throws the spell.
    func wantsCast(_ hand: SpellHand) -> Bool {
        (coordinator.caster?.phase(of: hand).isCasting ?? false) && !coordinator.castingState
            .releaseLatch
            .isWaiting(hand)
    }

    func advanceCastingCues(weaponsDrawn: Bool?) {
        guard let caster = coordinator.caster else { return }
        let completed = caster.takeCompletedCasts()
        var slots = Set(coordinator.castingState.castingViews.keys)
            .union(coordinator.castingState.handArt.keys)
            .union(coordinator.castingState.graphHands.keys)
        for key in caster.castingActors + [.player] {
            for hand in SpellHand.allCases {
                slots.insert(CastSlot(caster: key, hand: hand))
            }
        }
        let ordered = slots.sorted {
            ($0.caster, $0.hand.rawValue) < ($1.caster, $1.hand.rawValue)
        }
        let shownBefore = coordinator.castingState.handArt
        for slot in ordered {
            let state = caster.state(of: slot.hand, on: slot.caster)
            let new = view(of: state)
            let cast = completed.last { $0.slot == slot }?.spell
            advanceGraphEvents(of: slot, state: state, cast: cast != nil)
            let cues = CastingCueRule.cues(
                from: coordinator.castingState.castingViews[slot] ?? CastingHandView(),
                to: new,
                cast: cast,
                isPlayer: slot.caster == .player
            )
            emit(cues, by: slot.caster)
            coordinator.castingState.castingViews[slot] = new.phase == .idle ? nil : new
            let wanted = slot.caster == .player
                ? (weaponsDrawn == true ? shownSpell(in: slot.hand) : nil)
                : (state.phase.isCasting ? state.spell : nil)
            emit(
                CastingCueRule.artCues(
                    slot.hand, shown: coordinator.castingState.handArt[slot], wanted: wanted
                ),
                by: slot.caster
            )
            coordinator.castingState.handArt[slot] = wanted
        }
        emitDrawCues(from: shownBefore)
        if coordinator.castingState.wasWeaponsDrawn == true, weaponsDrawn == false {
            coordinator.weaponArchetypes.dismissBoundWeaponsOnSheathe(of: .player)
        }
        coordinator.castingState.wasWeaponsDrawn = weaponsDrawn
    }

    private func emitDrawCues(from shownBefore: [CastSlot: ReferenceKey]) {
        let shown = coordinator.castingState.handArt
        for key in Set(shownBefore.keys.map(\.caster)).union(shown.keys.map(\.caster)).sorted() {
            let spells: ([CastSlot: ReferenceKey]) -> Set<ReferenceKey> = { art in
                Set(art.filter { $0.key.caster == key }.values)
            }
            emit(CastingCueRule.drawCues(from: spells(shownBefore), to: spells(shown)), by: key)
        }
    }

    /// What the player's drawn `hand` shows: its spell or scroll, else the enchantment of
    /// the staff or other weapon in it, unless that one works all the time it is worn.
    private func shownSpell(in hand: SpellHand) -> ReferenceKey? {
        if let spell = readiedSpell(in: hand) {
            return spell
        }
        guard
            let held = coordinator.heldStaves.heldEnchantment(
                of: .player, in: hand, where: { !$0.isWorn }
            )
        else { return nil }
        coordinator.castingState.itemSpells[held.spell.key] = held.spell
        return held.spell.key
    }

    /// The spell the player holds ready in `hand`.
    private func readiedSpell(in hand: SpellHand) -> ReferenceKey? {
        guard
            let caster = coordinator.caster,
            let holder = coordinator.world.actorValueHolder(for: .player)
        else { return nil }
        return caster.spellbook.state(of: holder).spell(in: hand)
    }

    /// The readout line: how many cues went out, the last one, and a waiting release.
    var castingCueText: String {
        let last = coordinator.castingState.lastCastingCue.map { "; last: \($0)" } ?? ""
        let waiting = SpellHand.allCases.filter(coordinator.castingState.releaseLatch.isWaiting)
            .map { "; release waits for \(SpellFireGraphNames.event(of: $0))" }
            .joined()
        let event = coordinator.castingState.lastGraphEvent.map { "; graph: \($0)" } ?? ""
        return "Casting cues: \(coordinator.castingState.castingCueCount)\(last)\(waiting)\(event)"
    }

    /// A hand whose charge has not started yet makes no sound.
    private func view(of state: SpellCastState) -> CastingHandView {
        guard !(state.phase == .charging && state.awaitsBeginCast) else {
            return CastingHandView()
        }
        let spell = state.spell.flatMap { coordinator.caster?.castable($0) }
        return CastingHandView(
            phase: state.phase,
            spell: state.spell,
            isDualCast: state.isDualCast,
            isConcentration: coordinator.caster?.isConcentration(state) == true,
            chargesAtOnce: spell.map { $0.chargeSeconds <= 0 } == true
        )
    }

    private func emit(_ cues: [CastingCue], by key: ReferenceKey) {
        for cue in cues {
            guard
                let spell = coordinator.caster?.castable(cue.spell)
                ?? coordinator.castingState.itemSpells[cue.spell],
                let effect = Self.mainEffect(of: spell)
            else { continue }
            if case let .art(hand) = cue.what, let light = effect.effect.data?.castingLight {
                coordinator.pendingCommands.append(.castingLight(
                    light, plugin: effect.sourcePlugin, caster: key, hand: hand,
                    starts: cue.starts
                ))
            }
            guard let command = command(for: cue, effect: effect, caster: key) else { continue }
            coordinator.pendingCommands.append(command)
            coordinator.castingState.castingCueCount += 1
            if cue.starts {
                coordinator.castingState.lastCastingCue =
                    "\(Self.name(of: cue.what)) of \(spell.displayName)"
            }
        }
    }

    private func command(
        for cue: CastingCue, effect: ResolvedMagicEffect, caster key: ReferenceKey
    ) -> MagicCommand? {
        switch cue.what {
        case let .sound(kind):
            guard
                let store = coordinator.effects?.effects,
                let descriptor = effect.effect.sounds.first(where: { $0.kind == kind.rawValue })?
                    .descriptor,
                let id = store.resolvedID(descriptor, fromPlugin: effect.sourcePlugin),
                let formID = store.loadOrderFormID(id)
            else { return nil }
            return .castingSound(formID, caster: key, starts: cue.starts)
        case let .art(hand):
            guard let art = effect.effect.data?.castingArt else { return nil }
            return .castingArt(
                art, plugin: effect.sourcePlugin, caster: key, hand: hand, starts: cue.starts
            )
        }
    }

    static func mainEffect(of spell: ResolvedSpell) -> ResolvedMagicEffect? {
        MainMagicEffect.index(
            of: spell.effects, concentration: spell.data?.castingType == .concentration
        ).flatMap { spell.effects[$0].effect }
    }

    private static func name(of what: CastingCue.What) -> String {
        switch what {
        case let .sound(kind): "\(kind.name) sound"
        case .art(.left): "left hand art"
        case .art(.right): "right hand art"
        }
    }
}
