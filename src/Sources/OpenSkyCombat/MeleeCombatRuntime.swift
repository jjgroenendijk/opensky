// Melee combat: turns player intent into graph events, reads the graph's answer,
// and resolves the hit on the contact frame. Order per frame: `acceptFrame(_:)`
// raises events; the graph steps; `handleGraphEvents(_:)` advances the state and
// applies damage. No engine-side attack timer. All world access goes through
// `MeleeCombatWorld`. See docs/skyrim/combat/melee.md.

import Foundation
public import OpenSkyActorsInterface
import OpenSkyBehavior
public import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import simd

@MainActor
public final class MeleeCombatRuntime {
    /// How many hit records the trace keeps. A swing through a crowd lands
    /// several at once, so this is a handful of swings rather than a handful
    /// of hits.
    static let traceLimit = 16

    let settings: CombatSettings
    public internal(set) var state = MeleeCombatState()
    /// The most recent landed hits, oldest first.
    private(set) var trace: [MeleeHitRecord] = []
    /// Swings that reached their contact frame, and hits those swings landed.
    /// The two differ by every swing that connected with nothing, which is
    /// most of them.
    public private(set) var swingCount = 0
    private(set) var hitCount = 0

    /// The weapon the player is swinging. Written when equipment resolves; the
    /// unarmed profile until then. Its `handType` is what `iRightHandType`
    /// reports, so the graph plays that weapon's own equip and attack clips.
    public var weapon = MeleeWeaponProfile.unarmed

    /// What the left hand is holding, written to `iLeftHandType`. Separate from
    /// `weapon` because the left hand holds things a `MeleeWeaponProfile`
    /// cannot describe — a shield, a torch, a readied spell — and because a
    /// two-handed weapon occupies both hands while still being one profile.
    /// Empty until equipment resolves one.
    public var offHand = CombatHandType.handToHand
    /// The left hand's melee weapon, or its fist. With one, the block button attacks with it.
    public var leftWeapon: MeleeWeaponProfile?
    /// The hand of the swing in progress, set with `strikeKind`.
    public internal(set) var strikeHand = MeleeStrikeHand.right
    /// The weapon of the blow that lands now, for the hit record.
    private(set) var landingWeapon: FormID?
    /// The hand that holds it.
    private(set) var landingHand = MeleeStrikeHand.right
    /// The hand of the press the hold clock is timing.
    var pendingHand = MeleeStrikeHand.right
    var pendingLeftAttack = false
    var wasLeftHeld = false
    /// A dual press was made and a button of it is still down.
    var awaitsDualRelease = false

    /// Resolves the IPCT chain for a landed hit. Nil in a synthetic session,
    /// and then hits are silent rather than absent.
    var impacts: MeleeImpactResolver?

    /// Holds the guard up from something other than the mouse button. Ored
    /// with the frame's intent, so releasing the button does not drop a guard
    /// a probe or a headless driver put up.
    public var panelBlocking = false
    /// Power attack and bash damage, stamina, and reach.
    var powerAttacks = PowerAttackSettings.vanilla {
        didSet { hold.powerAttackDelay = powerAttacks.holdDelay }
    }

    /// The Block experience of a blocked blow and a bash.
    var skillUses = MeleeSkillUseSettings.vanilla
    /// Stagger strength and chance.
    var staggers = StaggerSettings.vanilla
    /// Seeded, so a fight replays; drawn from only for the `iStaggerAttackChance` roll.
    var staggerRandom = ConditionRandom()
    /// What the swing in progress is, set when its start event is raised.
    public internal(set) var strikeKind = MeleeStrikeKind.normal
    /// The direction of the power attack in progress, nil for any other strike.
    public internal(set) var powerDirection: MeleePowerDirection?
    /// The race attack data (`ATKD`) of the strike in progress, nil without any.
    var strikeAttack: RaceAttack.Properties?
    var hold = MeleeHold()
    var pendingPower = false
    /// A press resolved mid-swing, waiting for the combo window.
    var queuedOutcome: MeleeHoldOutcome?

    weak var world: (any MeleeCombatWorld)?
    /// Targets this swing has already landed on, cleared when the swing id
    /// changes. Keyed by reference rather than by index, so a target that
    /// leaves and re-enters the list mid-swing is still only hit once.
    var hitThisSwing: Set<ReferenceKey> = []
    private var hitSwingID = 0
    /// Intent edges, so an event is raised on the change rather than every
    /// frame.
    private var wasBlocking = false
    var pendingAttack = false
    var requestedAttack = false
    private var pendingToggle = false
    /// The right hand the graph drew. A different hand while drawn sheathes first, then
    /// draws: the graph picks its weapon behaviour only on the equip event, and
    /// `Magic_Behavior_State` ignores `WeapEquip`.
    private var drawnRightHand: CombatHandType?
    /// The hands of the last draw request. The graph's drawn-hand variables keep these
    /// numbers until the next completed draw or sheathe, however the equipment changes
    /// (docs/skyrim/animation/actor-state-graph.md#drawn-hands).
    public private(set) var heldRightHand = CombatHandType.handToHand
    public private(set) var heldLeftHand = CombatHandType.handToHand
    /// The redraw waits for the sheathe's end event: a `WeapEquip` raised while still in
    /// `Weap_Unequip_State` cancels the sheathe clip and goes back to `Weap_Readied_State`.
    private var redraw: RedrawPhase?

    init(settings: CombatSettings, world: (any MeleeCombatWorld)? = nil) {
        self.settings = settings
        self.world = world
    }

    // MARK: - Intent

    /// Takes one frame of melee intent and raises the events its edges imply.
    ///
    /// Both one-shot presses latch rather than being consumed here, for the
    /// same reason jump does: a press between two rendered frames must still
    /// reach the graph, and must reach it exactly once.
    public func acceptFrame(_ intent: MeleeIntent) {
        if intent.attack {
            pendingAttack = true
        }
        if intent.toggleWeaponDrawn {
            requestWeaponToggle()
        }
        noteLeftButton(intent.leftAttackHeld)
        dropPressesAfterDual(intent)
        // Variables before events, the same write-then-raise order the stagger
        // path uses: the equip event a draw raises is acted on against the hand
        // types, so a frame that equips a sword and draws it in one go must not
        // let the graph read the previous hand's number.
        writeVariables()
        raiseIntentEvents(blocking: intent.block || panelBlocking)
        if let world {
            resolveHold(intent, world: world)
        }
    }

    /// Latches one swing for the readout's Attack button. It has no hold time, so the
    /// dual-press window does not drop it as it drops a mouse button's short tap.
    public func requestAttack() {
        pendingAttack = true
        requestedAttack = true
    }

    /// Latches one draw or sheath, whichever the current state implies.
    public func requestWeaponToggle() {
        pendingToggle = true
    }

    /// Asks for a specific draw state rather than a toggle, which is what a
    /// checkbox means. A request that matches the current state does nothing.
    func setWeaponDrawn(_ drawn: Bool) {
        guard drawn != state.drawState.isWeaponInHand else { return }
        requestWeaponToggle()
    }

    // MARK: - Graph events

    /// Advances the melee state by one frame's drained graph events, resolving
    /// a hit on every contact frame among them.
    ///
    /// - Returns: the hits this frame landed, in the order they were resolved.
    @discardableResult
    public func handleGraphEvents(_ names: [String]) -> [MeleeHitRecord] {
        var landed: [MeleeHitRecord] = []
        if case .sheathing = redraw, names.contains(where: CombatGraphNames.sheatheEnds.contains) {
            redraw = .unequipped
        }
        for change in state.handle(names) where change.openedHitWindow {
            swingCount += 1
            landed += resolveSwing()
        }
        if !state.attackPhase.isAttacking {
            queuedOutcome = nil
        }
        state.endFrame()
        writeVariables()
        return landed
    }

    /// Ages the player's stagger mark, which lasts at most `fStaggerMaxDuration`.
    func advanceStagger(by seconds: Float) {
        state.ageStagger(by: seconds, limit: staggers.maxDuration)
    }

    /// Forgets every edge and every in-flight swing. Called when the bridge
    /// resets, so a teleport cannot land the hit the swing before it was
    /// interrupted by.
    func reset() {
        state.reset()
        trace = []
        swingCount = 0
        hitCount = 0
        hitThisSwing = []
        hitSwingID = 0
        wasBlocking = false
        pendingAttack = false
        requestedAttack = false
        pendingToggle = false
        redraw = nil
        drawnRightHand = nil
        pendingPower = false
        queuedOutcome = nil
        hold.reset()
        resetHands()
        strikeKind = .normal
        powerDirection = nil
        strikeAttack = nil
    }

    // MARK: - Private

    /// Raises the events this frame's intent edges imply, in a fixed order so
    /// a frame that changes several things at once produces the same sequence
    /// on every run.
    private func raiseIntentEvents(blocking: Bool) {
        guard let world else { return }
        drawOnSheathedPress(blockPressed: blocking && !wasBlocking)
        if pendingToggle {
            pendingToggle = false
            if !world.meleeAttacker.refusesDrawAndSheathe {
                redraw = nil
                raiseEquipEvents(sheathing: state.drawState.isWeaponInHand, world: world)
            }
        } else if
            state.drawState == .drawn, let drawnRightHand,
            drawnRightHand != weapon.handType
        {
            // A weapon swapped for fists, a staff, a spell, or a torch stays away.
            redraw = drawnRightHand.isPutAway(byRight: weapon.handType)
                ? nil : .sheathing
            raiseEquipEvents(sheathing: true, world: world)
        } else if redraw == .unequipped, state.drawState == .sheathed {
            redraw = nil
            raiseEquipEvents(sheathing: false, world: world)
        }
        if blocking != wasBlocking {
            wasBlocking = blocking
            world.raiseCombatEvent(
                blocking ? CombatGraphNames.blockStart : CombatGraphNames.blockStop,
                on: nil
            )
        }
        latchPresses(blocking: blocking)
    }

    /// With the weapon sheathed, a press of either button only draws, as Ready Weapon
    /// does (docs/skyrim/combat/attack-input.md#each-button). The press itself is spent.
    private func drawOnSheathedPress(blockPressed: Bool) {
        guard
            state.drawState == .sheathed, pendingAttack || pendingLeftAttack || blockPressed
        else { return }
        pendingAttack = false
        pendingLeftAttack = false
        pendingToggle = true
    }

    /// Raises the pair of events one draw or sheath request implies. `weaponDraw`
    /// and `weaponSheathe` are the intent, and no vanilla transition reads them. The
    /// second event is the one `0_master.hkx` transitions on.
    private func raiseEquipEvents(sheathing: Bool, world: any MeleeCombatWorld) {
        world.raiseCombatEvent(
            sheathing ? CombatGraphNames.weaponSheathe : CombatGraphNames.weaponDraw,
            on: nil
        )
        drawnRightHand = sheathing ? nil : weapon.handType
        if !sheathing {
            heldRightHand = weapon.handType
            heldLeftHand = offHand
        }
        if sheathing {
            // One name for both branches: `Weap_Readied_State` and
            // `Magic_Behavior_State` each carry an `Unequip` transition.
            world.raiseCombatEvent(CombatGraphNames.unequip, on: nil)
        } else {
            world.raiseCombatEvent(
                weapon.handType.drawsAsMagic
                    ? CombatGraphNames.magicEquip
                    : CombatGraphNames.weapEquip,
                on: nil
            )
        }
    }

    /// Publishes the melee state into the graph variables the census names.
    private func writeVariables() {
        guard let world else { return }
        world.writeCombatVariable(
            .bool(state.attackPhase.isAttacking), named: CombatGraphNames.isAttacking
        )
        world.writeCombatVariable(
            .bool(state.isBlocking), named: CombatGraphNames.isBlocking
        )
        world.writeCombatVariable(
            .bool(state.isStaggering), named: CombatGraphNames.isStaggering
        )
        world.writeCombatVariable(
            .real(weapon.speed), named: CombatGraphNames.weaponSpeedMult
        )
        world.writeCombatVariable(weapon.handType.graphValue, named: CombatGraphNames.rightHandType)
        world.writeCombatVariable(offHand.graphValue, named: CombatGraphNames.leftHandType)
    }

    /// Runs the sweep for the swing now at its contact frame and applies every
    /// hit it found.
    private func resolveSwing() -> [MeleeHitRecord] {
        guard let world else { return [] }
        if hitSwingID != state.swingID {
            hitSwingID = state.swingID
            hitThisSwing = []
        }
        let attacker = world.meleeAttacker
        let hits = struckActors(world: world)
        strikeObjects(in: strikeVolume(of: attacker), near: attacker, world: world)
        return hits.flatMap { hit in
            strikeWeapons.enumerated().map { index, weapon in
                landingHand = strikeHand.hand(ofWeapon: index)
                return apply(hit, weapon: weapon, world: world)
            }
        }
    }

    /// A swing that reaches a destructible object deals it the same damage as an actor.
    private func strikeObjects(
        in volume: ShapeSweepQuery, near attacker: MeleeAttacker, world: any MeleeCombatWorld
    ) {
        let search = strikeReach(of: attacker) + attacker.capsule.height
        let objects = MeleeHitDetector.hits(
            swing: volume,
            targets: world.meleeDestructibles(within: search, of: attacker.feet),
            attacker: attacker.key,
            alreadyHit: hitThisSwing
        )
        for object in objects {
            hitThisSwing.insert(object.target)
            for weapon in strikeWeapons {
                let damage = MeleeSwingDamage(owner: self)
                    .resolveDamage(on: object.target, weapon: weapon, world: world)
                world.damageMeleeDestructible(object.target, amount: damage.applied)
            }
        }
    }

    /// Damage, stagger, enchantment and impact sound for one hit.
    private func apply(
        _ hit: MeleeHit, weapon: MeleeWeaponProfile, world: any MeleeCombatWorld
    ) -> MeleeHitRecord {
        hitThisSwing.insert(hit.target)
        hitCount += 1
        landingWeapon = weapon.weapon
        let damage = MeleeSwingDamage(owner: self)
            .resolveDamage(on: hit.target, weapon: weapon, world: world)
        let landing = MeleeBlowLanding(
            world: world, weapon: weapon, kind: strikeKind,
            skillUses: skillUses, staggers: staggers, impacts: impacts
        )
        let staggered = landing.land(hit, damage: damage, random: &staggerRandom)
        let record = MeleeHitRecord(
            target: hit.target,
            damage: damage,
            staggered: staggered,
            kind: strikeKind
        )
        trace.append(record)
        if trace.count > Self.traceLimit {
            trace.removeFirst(trace.count - Self.traceLimit)
        }
        return record
    }
}

private enum RedrawPhase: Equatable {
    case sheathing
    case unequipped
}

/// The damage of the swing in progress, with its power or bash terms.
@MainActor
struct MeleeSwingDamage {
    let owner: MeleeCombatRuntime
}
