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
    /// What the hit frame in progress strikes with; nil between hit frames.
    private(set) var frameStrike: HitFrameStrike?
    /// The hand of the press the hold clock is timing.
    var pendingHand = MeleeStrikeHand.right
    var pendingLeftAttack = false
    var wasLeftHeld = false
    /// The button of a casting hand went down in this frame, and was down in the last one.
    var castPressed = false
    var wasCastHeld = false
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
    /// The start event of the strike in progress.
    var strikeEvent: String?
    var hold = MeleeHold()
    var pendingPower = false
    /// A press resolved mid-swing, waiting for the combo window.
    var queuedOutcome: MeleeHoldOutcome?

    weak var world: (any MeleeCombatWorld)?
    private var hitSwingID = 0
    /// Intent edges, so an event is raised on the change rather than every
    /// frame.
    private var wasBlocking = false
    var pendingAttack = false
    var requestedAttack = false
    private var pendingToggle = false
    /// The player's own order that started in this frame: true draws, false puts away.
    var readyOrder: Bool?
    /// The right hand the graph drew. A different hand while drawn sheathes first, then
    /// draws: the graph picks its weapon behaviour only on the equip event, and
    /// `Magic_Behavior_State` ignores `WeapEquip`.
    private var drawnRightHand: CombatHandType?
    /// The hands of the last draw request. The graph's drawn-hand variables keep these
    /// numbers until the next completed draw or sheathe, however the equipment changes
    /// (docs/skyrim/animation/actor-state-graph.md#drawn-hands).
    public private(set) var heldRightHand = CombatHandType.handToHand
    public private(set) var heldLeftHand = CombatHandType.handToHand
    var replacedHands = ReplacedHandTypes()
    /// The redraw waits for the sheathe's end event: a `WeapEquip` raised while still in
    /// `Weap_Unequip_State` cancels the sheathe clip and goes back to `Weap_Readied_State`.
    private var redraw: RedrawPhase?
    /// The equip or unequip event sent last, and the recoil event sent last.
    var equipEvent: String?
    var recoilEvent: String?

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
        castPressed = intent.castHeld && !wasCastHeld
        wasCastHeld = intent.castHeld
        dropPressesAfterDual(intent)
        // Variables before events, the same write-then-raise order the stagger
        // path uses: the equip event a draw raises is acted on against the hand
        // types, so a frame that equips a sword and draws it in one go must not
        // let the graph read the previous hand's number.
        writeVariables()
        noteHands()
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
        if names.contains(CombatGraphNames.preHitFrame), let world {
            world.noteGrips(of: world.meleeAttacker.key)
        }
        for frame in state.handle(names).compactMap(\.hitFrame) {
            if hitSwingID != state.swingID {
                hitSwingID = state.swingID
                swingCount += 1
            }
            payHitFrame()
            landed += resolve(frame)
        }
        if !state.attackPhase.isAttacking {
            queuedOutcome = nil
        }
        answerRefusals()
        state.endFrame()
        writeVariables()
        return landed
    }

    /// Forgets every edge and every in-flight swing. Called when the bridge
    /// resets, so a teleport cannot land the hit the swing before it was
    /// interrupted by.
    func reset() {
        state.reset()
        trace = []
        swingCount = 0
        hitCount = 0
        hitSwingID = 0
        wasBlocking = false
        pendingAttack = false
        requestedAttack = false
        pendingToggle = false
        readyOrder = nil
        redraw = nil
        equipEvent = nil
        recoilEvent = nil
        drawnRightHand = nil
        replacedHands = ReplacedHandTypes()
        pendingPower = false
        queuedOutcome = nil
        hold.reset()
        resetHands()
        strikeKind = .normal
        powerDirection = nil
        strikeAttack = nil
        strikeEvent = nil
    }

    // MARK: - Private

    /// Raises the events this frame's intent edges imply, in a fixed order so
    /// a frame that changes several things at once produces the same sequence
    /// on every run.
    private func raiseIntentEvents(blocking: Bool) {
        guard let world else { return }
        guard !world.meleeAttacker.refusesActions else {
            pendingAttack = false
            pendingLeftAttack = false
            pendingToggle = false
            return
        }
        drawOnSheathedPress(blockPressed: blocking && !wasBlocking)
        if world.meleeAttacker.refusesDraw, !state.drawState.isWeaponInHand {
            pendingToggle = false
        }
        if pendingToggle {
            pendingToggle = false
            redraw = nil
            readyOrder = !state.drawState.isWeaponInHand
            raiseEquipEvents(sheathing: state.drawState.isWeaponInHand, world: world)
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
            state.drawState == .sheathed,
            pendingAttack || pendingLeftAttack || blockPressed || castPressed
        else { return }
        pendingAttack = false
        pendingLeftAttack = false
        pendingToggle = true
    }

    /// Starts a draw or a sheathe with the event `0_master.hkx` transitions on.
    func raiseEquipEvents(sheathing: Bool, world: any MeleeCombatWorld) {
        state.request(sheathing: sheathing)
        replacedHands.equipChangeSent()
        drawnRightHand = sheathing ? nil : weapon.handType
        if !sheathing {
            heldRightHand = weapon.handType
            heldLeftHand = offHand
        }
        // One sheathe name for both branches: `Weap_Readied_State` and
        // `Magic_Behavior_State` each carry an `Unequip` transition.
        let drawEvent = weapon.handType.drawsAsMagic
            ? CombatGraphNames.magicEquip : CombatGraphNames.weapEquip
        let event = sheathing ? CombatGraphNames.unequip : drawEvent
        equipEvent = event
        world.raiseCombatEvent(event, on: nil)
    }

    /// Runs the sweep of one hit frame and applies every hit it found. A bash strikes with
    /// the right hand's gear, whatever its hit frame names.
    private func resolve(_ frame: HitFrameEvent) -> [MeleeHitRecord] {
        guard let world else { return [] }
        let strike = strikeKind.isBash
            ? HitFrameStrike(right: weapon)
            : HitFrameStrike(
                frame,
                attacksLeft: strikeHand == .left
                    || strikeAttack?.flags.contains(.leftHand) == true,
                right: weapon, left: leftWeapon
            )
        frameStrike = strike
        defer { frameStrike = nil }
        let hits = struckActors(world: world)
        let reached = hits.map(\.target) + [mainStrike(world: world)?.target].compactMap(\.self)
        if reached.allSatisfy(world.isGhost) {
            strikeSurface(with: strike, world: world)
        }
        landingHand = strike.hand
        return hits.map { apply($0, weapon: strike.weapon, world: world) }
    }

    /// A swing that reaches no actor, or only a ghost, strikes what the player looks at.
    private func strikeSurface(with strike: HitFrameStrike, world: any MeleeCombatWorld) {
        guard
            let view = world.meleeView,
            let object = world.strikeSurface(SurfaceSwing(
                attacker: world.meleeAttacker.key, origin: view.origin, direction: view.direction,
                weapon: strike.weapon, isBash: strikeKind.isBash,
                hand: strikeKind.isBash ? NPCLaunchNode.bashHand(of: strikeAttack) : strike.hand
            ))
        else { return }
        let damage = MeleeSwingDamage(owner: self)
            .resolveDamage(on: object, weapon: strike.weapon, world: world)
        world.damageMeleeDestructible(object, amount: damage.applied)
    }

    /// Damage, stagger, enchantment and impact sound for one hit.
    private func apply(
        _ hit: MeleeHit, weapon: MeleeWeaponProfile, world: any MeleeCombatWorld
    ) -> MeleeHitRecord {
        hitCount += 1
        landingWeapon = weapon.weapon
        let damage = MeleeSwingDamage(owner: self)
            .resolveDamage(on: hit.target, weapon: weapon, world: world)
        let landing = MeleeBlowLanding(
            world: world, weapon: weapon, blow: blow(world: world, weapon: weapon),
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

/// The damage of the swing in progress.
@MainActor
struct MeleeSwingDamage {
    let owner: MeleeCombatRuntime
}

extension MeleeCombatRuntime {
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
}
