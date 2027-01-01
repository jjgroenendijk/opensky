// The cast loop: a hand's cast becomes spent magicka and applied effects. World
// access goes through `CasterWorld`. Fire-and-forget: `begin` charges,
// `advance` takes the cost evenly and reaches ready, `release` applies.
// Concentration charges continuously and applies once per second.
// See docs/skyrim/magic/spellcasting.md.

import Foundation
public import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyPhysics
public import OpenSkyProgressionInterface
import simd

/// What a cast needs from the world it happens in. A protocol, so the shared
/// active-effect runtime is not copied. It refines `SpellHitApplying`, so a spell
/// and a projectile land through one implementation.
@MainActor
public protocol CasterWorld: SkillUseReporting, SpellHitApplying {
    /// Whole game days elapsed, which is what the once-per-day power rule
    /// compares.
    var castingGameDay: Int32 { get }

    /// The caster rides a dragon in the air (`IsOnFlyingMount`).
    func castsFromFlyingMount(key: ReferenceKey) -> Bool

    /// The player holds an object or an actor, by hand or by a spell.
    var playerHoldsSomething: Bool { get }

    /// Applies one spell's effect list to `target`.
    ///
    /// - Returns: how many timed effects were stored.
    func applyCastEffects(
        _ entries: [MagicItemEffect],
        origin: (plugin: String, source: ActiveEffectSource),
        caster: ReferenceKey,
        on target: ActorValueHolder
    ) -> Int

    /// Launches `payload`'s projectile from the caster along the aim ray.
    /// - Returns: false when nothing left the caster: no PROJ, a missing record, or
    ///   one the flight model cannot integrate. Counted.
    @discardableResult
    func fireSpellProjectile(_ payload: SpellPayload) -> Bool

    /// Whether `payload` keeps a flame projectile alive while it is cast.
    func launchesFlame(_ payload: SpellPayload) -> Bool

    /// The effects of `payload` whose own explosion is a chain explosion.
    func chainEffects(of payload: SpellPayload) -> Set<FormID>

    /// How often the projectile of a held aimed spell launches again, or nil without one.
    func relaunchInterval(of payload: SpellPayload) -> Float?

    /// What `caster`'s aim ray reaches, for deliveries that need a target. The caster
    /// is a parameter, because NPCs cast through this runtime too.
    /// - Parameter range: SPIT's range in world units; zero means the session
    ///   maximum applies.
    func aimedSpellTarget(within range: Float, for caster: ReferenceKey) -> SpellAim

    /// Called once per cast that spent its cost, for the `CAST` story event.
    func spellWasCast(_ spell: ReferenceKey, by caster: ReferenceKey)

    /// What a held ray that carries `payload` reaches from the hand that casts it.
    func handAim(within range: Float, of payload: SpellPayload) -> SpellAim

    /// The actor a Target Actor spell takes: the one under the player's crosshair, else what
    /// the ray from the hand reaches.
    func targetActorAim(within range: Float, of payload: SpellPayload) -> SpellAim

    /// The actor in front of `caster` that a touch spell lands on.
    func touchTarget(of caster: ReferenceKey) -> ReferenceKey?

    /// Every actor a spell can reach, the caster among them.
    func spellHitCandidates() -> [MeleeTarget]

    /// Lands a target-location cast where the caster aims, or places it as a rune.
    /// - Returns: how many timed effects were stored.
    func deliverToLocation(
        _ payload: SpellPayload, spell: ResolvedSpell, caster: ActorValueHolder
    ) -> Int
}

extension CasterWorld {
    public func relaunchInterval(of _: SpellPayload) -> Float? {
        nil
    }

    public func spellWasCast(_: ReferenceKey, by _: ReferenceKey) {}

    public func chainEffects(of _: SpellPayload) -> Set<FormID> {
        []
    }

    public func launchesFlame(_: SpellPayload) -> Bool {
        false
    }

    /// A world with no mounts has no rider in the air.
    public func castsFromFlyingMount(key _: ReferenceKey) -> Bool {
        false
    }

    /// A world with no actors has nobody around a caster.
    public func spellHitCandidates() -> [MeleeTarget] {
        []
    }

    /// A world with no ground lands nothing at a location.
    public func deliverToLocation(
        _: SpellPayload, spell _: ResolvedSpell, caster _: ActorValueHolder
    ) -> Int {
        0
    }

    public func handAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        aimedSpellTarget(within: range, for: payload.caster)
    }

    public func targetActorAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        handAim(within: range, of: payload)
    }
}

/// One cast in flight, identified by who is casting and in which hand.
nonisolated public struct CastSlot: Hashable, Sendable {
    public let caster: ReferenceKey
    public let hand: SpellHand
}

/// Where a caster is aiming, and what is standing there.
nonisolated public struct SpellAim: Equatable, Sendable {
    /// The actor the aim ray reached, or nil when it reached nobody.
    public let target: ReferenceKey?
    /// Where the ray ended, world space — the actor it found, or the far end of
    /// the range. What an area application measures its radius from.
    public let position: SIMD3<Float>
    /// Every actor a landed spell could catch, for the area rule.
    public let candidates: [MeleeTarget]
    /// The ray hit an actor or the world, rather than ending at the range.
    public var hitSomething = false
    /// Where the ray struck, which for an actor is not its feet; nil on a miss.
    public var impactPoint: SIMD3<Float>?
    /// The ray struck a static object, the terrain, or the ground.
    public var hitFixedSurface = false
    /// The Havok layers of statics, the terrain, and the ground. The land names no layer.
    public static let fixedLayers: Set<UInt8> = [1, 13, 17]

    public init(
        target: ReferenceKey? = nil,
        position: SIMD3<Float> = SIMD3<Float>(),
        candidates: [MeleeTarget] = []
    ) {
        self.target = target
        self.position = position
        self.candidates = candidates
    }

    /// The reading a session with no world can give.
    public static let none = SpellAim()
}

@MainActor
public final class CasterRuntime {
    /// The most completed casts kept for the coordinator.
    static let completedCastLimit = ActiveEffectRuntime.maximumStepsPerAdvance

    public let spellbook: SpellbookRuntime
    public let values: any ActorValueAccess
    /// What the loop did and declined to do. Not `private(set)`: the ability
    /// half lives in `CasterRuntimeAbilities.swift` and a file-private setter
    /// would put it out of reach there, the same reason
    /// `ActiveEffectRuntime.tally` is internal.
    public var tally = CastingTally()
    /// The most recent outcome per hand, for a readout. The player's hands
    /// alone: an NPC's casts are reported through the combat loop's own
    /// readout, and letting every actor in a fight overwrite this would make
    /// the readout line say whatever the last skeever did.
    public private(set) var lastOutcome: [SpellHand: SpellCastOutcome] = [:]
    /// The player's refused casts since the coordinator last took them.
    public private(set) var playerFailures: [SpellCastFailure] = []
    /// Casters refused a Telekinesis or Grab Actor cast, which hear its fail sound.
    var refusedHolds: [ReferenceKey] = []

    /// The world a cast happens in. Readable across the satellites for the
    /// reason `tally` is settable across them.
    public private(set) weak var world: (any CasterWorld)?
    /// Every cast in flight, keyed by actor and hand, so two actors charging at once
    /// do not overwrite each other. Not `private`: the concentration half lives in
    /// `CasterRuntimeConcentration.swift`.
    public var casts: [CastSlot: SpellCastState] = [:]
    /// Whether each actor's hand button was down on the previous frame, so
    /// `acceptFrame` acts on edges rather than levels. Owned here rather than in
    /// the input satellite because an extension cannot add stored properties.
    private var heldButtons: [CastSlot: Bool] = [:]
    /// Seconds each first press of a possible dual cast has waited for the other hand.
    var waitingPresses: [CastSlot: Float] = [:]

    /// The perk runtime a cost is folded through, or nil without perk data. See
    /// `CasterRuntimePerkCost.swift`.
    public var perks: (any PerkAccess)?
    /// How skill lowers a cost before the perks act. See `CasterRuntimePerkCost.swift`.
    public var costSettings = SpellCostSettings.vanilla
    public var flyingMountSpells = FlyingMountSpellLists()
    /// True while a dual cast's effects are being applied, so a self delivery can
    /// mark its effects as dual cast.
    public private(set) var isApplyingDualCast = false
    /// The hand whose spell is released now.
    var castingHand: SpellHand?
    /// Casts a release completed since the coordinator last took them, newest last.
    private(set) var completedCasts: [CompletedCast] = []
    /// The staffs held in hands and their charge. Nil casts no staff.
    public weak var staffs: (any StaffCharging)?
    /// Every staff spell a hand began, by key, so a later frame finds it again.
    public var staffSpells: [ReferenceKey: ResolvedSpell] = [:]
    /// Whether a caster's concentration spell waits in `.ready` for its graph's spell-fire
    /// event. It starts at the end of the charge otherwise.
    public var waitsForSpellFire: (ReferenceKey) -> Bool = { _ in false }
    /// Whether a caster's charge waits for its graph's begin-cast event. It starts at once
    /// otherwise.
    public var waitsForBeginCast: (ReferenceKey) -> Bool = { _ in false }

    public init(
        spellbook: SpellbookRuntime,
        values: any ActorValueAccess,
        world: (any CasterWorld)? = nil
    ) {
        self.spellbook = spellbook
        self.values = values
        self.world = world
    }

    // MARK: - Casting

    /// Starts a cast in `hand`.
    @discardableResult
    public func begin(_ hand: SpellHand, on caster: ActorValueHolder) -> SpellCastOutcome {
        let staff = staffs?.staffSpell(in: hand, of: caster)
        if let staff {
            staffSpells[staff.key] = staff
        }
        guard let key = staff?.key ?? spellbook.state(of: caster).spell(in: hand) else {
            return record(hand, on: caster, .failed(.noSpellReadied(hand)))
        }
        guard let spell = castable(key) else {
            return record(hand, on: caster, .failed(.unknownSpell(key)))
        }
        if let refusal = refusal(for: spell, key: key, caster: caster) {
            return record(hand, on: caster, .failed(refusal))
        }
        if !spell.isStaff, joinDualCast(hand, spell: spell, caster: caster) {
            let lead = state(of: hand.other, on: caster.key)
            return record(hand, on: caster, .charging(
                spell: key, chargeTime: max(0, chargeTime(of: spell, dual: true) - lead.charged)
            ))
        }
        let otherHand = state(of: hand.other, on: caster.key).phase.isCasting
        if MultiCastRule.refuses(spell, otherHandCasting: otherHand) {
            return record(hand, on: caster, .failed(.castingAnother))
        }
        var state = SpellCastState()
        state.beginCharge(key)
        let waits = waitsForBeginCast(caster.key)
        if waits {
            state.awaitBeginCast()
        }
        casts[slot(hand, caster)] = state
        let charge = chargeTime(of: spell, dual: false)
        guard charge <= 0, !waits else {
            return record(hand, on: caster, .charging(spell: key, chargeTime: charge))
        }
        return record(hand, on: caster, finishCharge(hand, spell: spell, caster: caster))
    }

    /// Releases the cast input in `hand`.
    @discardableResult
    public func release(_ hand: SpellHand, on caster: ActorValueHolder) -> SpellCastOutcome {
        let hand = leadHand(of: hand, on: caster.key)
        var state = state(of: hand, on: caster.key)
        guard let key = state.spell, let spell = castable(key) else {
            casts[slot(hand, caster)] = SpellCastState()
            return record(hand, on: caster, .ignored)
        }
        switch state.phase {
        case .idle:
            return .ignored
        case .charging:
            let remaining = max(0, chargeTime(of: spell, dual: state.isDualCast) - state.charged)
            giveBack(state, to: caster)
            casts[slot(hand, caster)] = SpellCastState()
            endDualPartner(of: hand, lead: state, caster: caster)
            return record(hand, on: caster, .failed(.notCharged(remaining: remaining)))
        case .ready where spell.data?.castingType == .concentration:
            guard case .concentrating = fire(hand, on: caster) else {
                return .ignored
            }
            return release(hand, on: caster)
        case .ready:
            return record(hand, on: caster, cast(hand, spell: spell, caster: caster))
        case .concentrating:
            state.requestRelease()
            casts[slot(hand, caster)] = state
            guard state.held >= max(0, spell.data?.castDuration ?? 0) else {
                return .ignored
            }
            return record(hand, on: caster, stopConcentration(hand, spell: key, caster: caster))
        }
    }

    /// Ends whatever `hand` is doing without casting it. The paid part of a charge comes back,
    /// unless `losesPayment` (docs/skyrim/magic/spellcasting.md#the-cast).
    public func cancel(
        _ hand: SpellHand, on caster: ActorValueHolder, losesPayment: Bool = false
    ) {
        if !losesPayment {
            giveBack(state(of: leadHand(of: hand, on: caster.key), on: caster.key), to: caster)
        }
        if state(of: hand, on: caster.key).isDualCast {
            casts[slot(hand.other, caster)] = SpellCastState()
        }
        casts[slot(hand, caster)] = SpellCastState()
    }

    // MARK: - Advancing

    /// Runs one simulated frame of both hands.
    ///
    /// Delta 0 advances nothing, which is what a menu-paused frame delivers —
    /// the same rule regeneration and the effect tick follow.
    public func advance(delta: Float, on caster: ActorValueHolder) {
        guard delta > 0 else { return }
        let health = values.current(of: caster).health
        for hand in SpellHand.allCases {
            casts[CastSlot(caster: caster.key, hand: hand)]?.noteDualCastHealth(health)
            advance(hand, delta: delta, on: caster)
        }
    }

    // MARK: - Private

    /// Everything that refuses a cast before it starts.
    func refusal(
        for spell: ResolvedSpell,
        key: ReferenceKey,
        caster: ActorValueHolder
    ) -> SpellCastFailure? {
        guard spell.spellType != .ability else { return .abilityNotCastable }
        let delivery = spell.data?.delivery ?? .selfTarget
        guard SpellDelivery.isImplemented(delivery, castingType: spell.data?.castingType) else {
            return .deliveryUnsupported(delivery)
        }
        if
            world?.castsFromFlyingMount(key: caster.key) == true,
            !FlyingMountSpellRules.allows(spell, lists: flyingMountSpells)
        {
            return .notFromFlyingMount
        }
        if spell.holdsThings {
            guard caster.key == .player else { return .playerOnly }
            guard world?.playerHoldsSomething != true else { return .alreadyHolding }
        }
        if spell.spellType == .power, let world {
            let day = world.castingGameDay
            if spellbook.state(of: caster).hasSpentPower(key, onDay: day) {
                return .powerAlreadyUsedToday(day: day)
            }
        }
        let cost = cost(of: spell, caster: caster)
        let available = pool(for: spell, caster: caster)
        guard cost <= available else {
            return .shortfall(isStaff: spell.isStaff, cost: cost, available: available)
        }
        return nil
    }

    private func advance(_ hand: SpellHand, delta: Float, on caster: ActorValueHolder) {
        var state = state(of: hand, on: caster.key)
        guard let key = state.spell, let spell = castable(key) else { return }
        state.addAge(delta)
        casts[slot(hand, caster)] = state
        guard state.dualRole != .partner else { return }
        switch state.phase {
        case .idle, .ready:
            return
        case .charging:
            guard !state.awaitsBeginCast else { return }
            state.addCharge(delta)
            guard payCharge(of: spell, state: &state, caster: caster) else {
                casts[slot(hand, caster)] = SpellCastState()
                endDualPartner(of: hand, lead: state, caster: caster)
                return
            }
            casts[slot(hand, caster)] = state
            guard state.charged >= chargeTime(of: spell, dual: state.isDualCast) else { return }
            record(hand, on: caster, finishCharge(hand, spell: spell, caster: caster))
        case .concentrating:
            record(hand, on: caster, maintain(hand, spell: spell, delta: delta, caster: caster))
        }
    }

    /// The charge finished: a fire-and-forget spell waits for the release. A concentration
    /// spell starts, or waits for the spell-fire event when its caster's graph raises one.
    func finishCharge(
        _ hand: SpellHand,
        spell: ResolvedSpell,
        caster: ActorValueHolder
    ) -> SpellCastOutcome {
        var state = state(of: hand, on: caster.key)
        let concentration = spell.data?.castingType == .concentration
        guard concentration, !waitsForSpellFire(caster.key) else {
            state.makeReady()
            casts[slot(hand, caster)] = state
            return .ready(hand: hand, spell: state.spell ?? spell.key)
        }
        return startConcentration(hand, spell: spell, caster: caster)
    }

    /// One fire-and-forget cast: take the cost of a spell without a charge, apply the list.
    private func cast(
        _ hand: SpellHand,
        spell: ResolvedSpell,
        caster: ActorValueHolder
    ) -> SpellCastOutcome {
        let state = state(of: hand, on: caster.key)
        let cost = castCost(of: spell, dual: state.isDualCast, caster: caster)
        casts[slot(hand, caster)] = SpellCastState()
        endDualPartner(of: hand, lead: state, caster: caster)
        // A charge has paid the whole cost already, so only a spell without one pays here.
        if chargeTime(of: spell, dual: state.isDualCast) <= 0 {
            let available = pool(for: spell, caster: caster)
            guard cost <= available else {
                return .failed(
                    .shortfall(isStaff: spell.isStaff, cost: cost, available: available)
                )
            }
            pay(cost, for: spell, caster: caster)
        }
        // A dual cast gives the same experience as a cast with one hand.
        noteSkillUse(of: spell, amount: baseSkillUseAmount(of: spell), caster: caster)
        castingHand = hand
        defer { castingHand = nil }
        world?.spellWasCast(spell.key, by: caster.key)
        let stored = apply(spell, caster: caster, dual: state.isDualCast)
        notePowerSpent(spell, caster: caster)
        tally.noteCast()
        completedCasts.append(CompletedCast(slot: slot(hand, caster), spell: spell.key))
        completedCasts = completedCasts.suffix(Self.completedCastLimit)
        return .cast(SpellCastResult(
            magickaSpent: cost,
            entryCount: spell.record.effects.count,
            storedCount: stored,
            isDualCast: state.isDualCast
        ))
    }

    /// One application, with a dual cast's scaled entries when `dual` is set. The deliveries
    /// away from the caster live in `CasterRuntimeDelivery.swift`.
    public func apply(_ spell: ResolvedSpell, caster: ActorValueHolder, dual: Bool) -> Int {
        guard let world else { return 0 }
        let delivery = spell.data?.delivery ?? .selfTarget
        tally.note(delivery: delivery)
        let entries = dual ? dualCastEntries(of: spell) : spell.record.effects
        isApplyingDualCast = dual
        defer { isApplyingDualCast = false }
        var payload = spell.payload(caster: caster.key).dualCast(dual ? entries : nil)
        payload.chainEffects = world.chainEffects(of: payload)
        payload.hand = castingHand
        guard delivery != .selfTarget else {
            return world.applyFromSelf(payload, spell: spell, caster: caster)
        }
        return deliverAway(payload, spell: spell, caster: caster, world: world)
    }
}

extension CasterRuntime {
    func notePowerSpent(_ spell: ResolvedSpell, caster: ActorValueHolder) {
        guard spell.spellType == .power, let world else { return }
        spellbook.spendPower(spell.key, onDay: world.castingGameDay, on: caster)
    }

    /// The slot one actor's hand casts in.
    public func slot(_ hand: SpellHand, _ caster: ActorValueHolder) -> CastSlot {
        CastSlot(caster: caster.key, hand: hand)
    }

    /// Tallies an outcome and, for the player alone, keeps it as the readout's
    /// last line.
    @discardableResult
    public func record(
        _ hand: SpellHand,
        on caster: ActorValueHolder,
        _ outcome: SpellCastOutcome
    ) -> SpellCastOutcome {
        if let failure = outcome.failure {
            tally.note(failure)
            if [.alreadyHolding, .playerOnly].contains(failure) {
                refusedHolds.append(caster.key)
            }
        }
        if case .ignored = outcome {
            return outcome
        }
        if caster.key == .player {
            lastOutcome[hand] = outcome
            if let failure = outcome.failure {
                playerFailures.append(failure)
            }
        }
        return outcome
    }

    public func takePlayerFailures() -> [SpellCastFailure] {
        defer { playerFailures = [] }
        return playerFailures
    }

    /// Hands over the casts completed since the last call.
    func takeCompletedCasts() -> [CompletedCast] {
        defer { completedCasts = [] }
        return completedCasts
    }
}

// MARK: - Reading

extension CasterRuntime {
    public func state(of hand: SpellHand, on caster: ReferenceKey = .player) -> SpellCastState {
        casts[CastSlot(caster: caster, hand: hand)] ?? SpellCastState()
    }

    public func phase(of hand: SpellHand, on caster: ReferenceKey = .player) -> SpellCastPhase {
        state(of: hand, on: caster).phase
    }

    /// Whether either of `caster`'s hands is mid-cast, which is what magicka
    /// regeneration stands down for.
    public func isCasting(_ caster: ReferenceKey = .player) -> Bool {
        SpellHand.allCases.contains { phase(of: $0, on: caster).isCasting }
    }

    /// Every actor with a cast in flight, in key order. What the combat readout
    /// counts so an NPC mid-charge is visible rather than assumed.
    var castingActors: [ReferenceKey] {
        Set(casts.filter(\.value.phase.isCasting).keys.map(\.caster)).sorted()
    }
}

extension CasterRuntime {
    /// Whether `caster`'s `hand` button was down on the previous frame.
    /// Internal so the input satellite can read it.
    public func wasHeld(_ hand: SpellHand, on caster: ReferenceKey = .player) -> Bool {
        heldButtons[CastSlot(caster: caster, hand: hand)] ?? false
    }

    public func setHeld(_ hand: SpellHand, _ held: Bool, on caster: ReferenceKey = .player) {
        heldButtons[CastSlot(caster: caster, hand: hand)] = held
    }
}
