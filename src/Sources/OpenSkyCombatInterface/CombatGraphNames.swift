import Foundation
public import OpenSkyActorsInterface

nonisolated public enum CombatGraphNames: Sendable {
    // MARK: - Events raised into the graph

    /// The equip events `0_master.hkx` transitions on: `WeapEquip`, `Magic_Equip` and
    /// `Unequip`.
    public static let weapEquip = "WeapEquip"
    public static let magicEquip = "Magic_Equip"
    public static let unequip = "Unequip"
    /// Swing start and the release that ends a held power attack.
    public static let attackStart = "attackStart"
    public static let attackRelease = "attackRelease"
    public static let attackStop = "attackStop"
    /// A held press past the power-attack delay, by the way the player moves.
    public static let attackPowerStartInPlace = "attackPowerStartInPlace"
    public static let attackPowerStartForward = "attackPowerStartForward"
    public static let attackPowerStartBackward = "attackPowerStartBackward"
    public static let attackPowerStartLeft = "attackPowerStartLeft"
    public static let attackPowerStartRight = "attackPowerStartRight"
    /// An attack press with the guard up, and the held one.
    public static let bashStart = "bashStart"
    /// The left hand's and both hands' attacks: the `animationEvent` of the install's
    /// left-hand and dual-wield attack idles.
    public static let attackStartLeftHand = "attackStartLeftHand"
    public static let attackStartDualWield = "attackStartDualWield"
    public static let attackPowerStartDualWield = "attackPowerStartDualWield"
    public static let attackPowerStartInPlaceLeftHand = "attackPowerStartInPlaceLeftHand"
    public static let attackPowerStartForwardLeftHand = "attackPowerStartForwardLeftHand"
    public static let attackPowerStartBackLeftHand = "attackPowerStartBackLeftHand"
    public static let attackPowerStartLeftLeftHand = "attackPowerStartLeftLeftHand"
    public static let attackPowerStartRightLeftHand = "attackPowerStartRightLeftHand"
    /// The left punch, its power attack, and the power attack of both fists.
    public static let attackStartUnarmedLeft = "AttackStartH2HLeft"
    public static let attackPowerStartUnarmedLeft = "attackPowerStartForwardH2HLeftHand"
    public static let attackPowerStartUnarmedDual = "attackPowerStartH2HCombo"
    static let otherHandStarts = [
        attackStartLeftHand, attackStartDualWield, attackPowerStartDualWield,
        attackPowerStartInPlaceLeftHand, attackPowerStartForwardLeftHand,
        attackPowerStartBackLeftHand, attackPowerStartLeftLeftHand,
        attackPowerStartRightLeftHand,
        attackStartUnarmedLeft, attackPowerStartUnarmedLeft, attackPowerStartUnarmedDual
    ]
    public static let bashPowerStart = "bashPowerStart"
    public static let bashStop = "bashStop"
    /// Raising and dropping the guard.
    public static let blockStart = "blockStart"
    public static let blockStop = "blockStop"
    /// The stagger a landed hit inflicts, raised on the *target's* graph.
    /// `staggerbehavior.hkx` reads `staggerMagnitude` alongside it.
    public static let staggerStart = "staggerStart"
    public static let staggerStop = "staggerStop"
    /// The recoil of an attacker whose melee hit was blocked, and the large recoil of
    /// a bashed actor (docs/skyrim/combat/hit-reactions.md).
    public static let recoilStart = "recoilStart"
    public static let recoilLargeStart = "recoilLargeStart"
    public static let recoilStop = "recoilStop"

    /// Every event the melee runtime raises, in the order the bridge raises
    /// edges in.
    public static let raisedEvents = [
        weapEquip, magicEquip, unequip,
        attackStart, attackRelease, attackStop,
        attackPowerStartInPlace, attackPowerStartForward, attackPowerStartBackward,
        attackPowerStartLeft, attackPowerStartRight,
        bashStart, bashPowerStart
    ] + otherHandStarts + [
        blockStart, blockStop,
        staggerStart, staggerStop,
        recoilStart, recoilStop
    ]

    // MARK: - Events observed coming back out

    /// The clip marks for the frame the weapon leaves the sheathed node for the hand, which
    /// finishes the draw, and the frame it goes back.
    public static let weaponDraw = "weaponDraw"
    public static let beginWeaponSheathe = "BeginWeaponSheathe"
    /// The graph's own "equip finished" event, beside the clip's mark.
    public static let weapEquipOut = "WeapEquip_Out"
    /// The graph's own output, 1 while an equip clip plays. The kill-move roots test it.
    public static let isEquipping = "IsEquipping"
    public static let isUnequipping = "IsUnequipping"

    /// The default objects whose idles draw the weapon and put it away.
    public static let drawAction = "ActionDraw"
    public static let sheatheAction = "ActionSheath"

    /// The clip answer for the draw or the sheathe an actor's graph was sent last. The
    /// graph's own flag tells whether the clip still plays after it was taken.
    public static func drawClip(
        isSheathing: Bool, isTaken: Bool?, flag: (String) -> Bool?
    ) -> WeaponDrawClip {
        guard let plays = flag(isSheathing ? isUnequipping : isEquipping) else {
            return .missing
        }
        guard let isTaken else { return .playing }
        return isTaken && plays ? .playing : .refused
    }

    /// The graph's own output, false in a stagger and a recoil. An NPC in combat waits with a
    /// change of equipment while it is false.
    public static let isEquipAllowed = "bEquipOK"
    /// The graph's own output, true in the states an attack may start from. Declared and
    /// written only by `1hm_behavior.hkx`.
    public static let isAttackReady = "IsAttackReady"
    public static let unequipOut = "Unequip_Out"
    /// The end of a readied spell's equip clip, the spell hand's `WeapEquip_Out`.
    public static let magicEquipOut = "Magic_Equip_Out"
    /// A readied spell's sheathe end. Its `Unequip` goes straight back to
    /// `MT_Behavior_State`, so no `Unequip_Out` or `BeginWeaponSheathe` follows.
    public static let magicUnequipOut = "Magic_Unequip_Out"
    /// The events that end a sheathe, weapon or spell.
    public static let sheatheEnds: Set = [unequipOut, magicUnequipOut]
    /// The swing's audible start, ahead of any contact.
    public static let weaponSwing = "weaponSwing"
    /// The frame before contact, which opens the hit window.
    public static let preHitFrame = "preHitFrame"
    /// The contact frame itself. This is the one that runs the sweep.
    public static let hitFrame = "HitFrame"
    /// The attack clip's combo window: an `attackStart` raised between the two
    /// chains into the next swing. A left-hand clip, such as the left punch, fires
    /// the `Left` pair.
    public static let attackWinStart = "AttackWinStart"
    public static let attackWinEnd = "AttackWinEnd"
    public static let attackWinStartLeft = "AttackWinStartLeft"
    public static let attackWinEndLeft = "AttackWinEndLeft"
    /// Fired when a block absorbs a hit; `blockbehavior.hkx` plays the shield
    /// impact off it.
    public static let blockHitStart = "blockHitStart"

    /// Every event that starts a swing or a bash.
    public static let strikeStarts: Set<String> = Set([
        attackStart, bashStart, bashPowerStart,
        attackPowerStartInPlace, attackPowerStartForward, attackPowerStartBackward,
        attackPowerStartLeft, attackPowerStartRight
    ]).union(otherHandStarts)

    /// Every event the melee state machine acts on when the graph fires it.
    public static let observedEvents = [
        weaponDraw, beginWeaponSheathe,
        weapEquipOut, unequipOut, magicEquipOut, magicUnequipOut,
        weaponSwing, preHitFrame, hitFrame,
        attackWinStart, attackWinEnd, attackWinStartLeft, attackWinEndLeft,
        attackStart, attackStop, bashStart, bashStop, blockStart, blockStop,
        staggerStart, staggerStop, blockHitStart
    ]

    // MARK: - Variables

    /// Whether a swing is in progress. Bool, `0_master.hkx`.
    public static let isAttacking = "IsAttacking"
    /// Whether the guard is up. Bool.
    public static let isBlocking = "IsBlocking"
    /// Whether a stagger is playing. Bool, read by `staggerbehavior.hkx`.
    public static let isStaggering = "IsStaggering"
    /// How hard the stagger is. Real, 0...1 in vanilla authoring.
    public static let staggerMagnitude = "staggerMagnitude"
    /// Where the attacker stands, as a part of a full turn from the heading. Real, 0...1.
    public static let staggerDirection = "staggerDirection"
    /// Whether a hit reaction plays (bool), and how hard the blow was (real).
    public static let isRecoiling = "IsRecoiling"
    public static let recoilMagnitude = "recoilMagnitude"
    /// The WEAP `speed` multiplier the attack clips scale their rate by. Real.
    public static let weaponSpeedMult = "weaponSpeedMult"
    /// What each hand holds (`int32`), which picks the animation set in `weapequip.hkx`
    /// and `1hm_behavior.hkx`. `CombatHandType` is the encoding.
    public static let rightHandType = "iRightHandType"
    public static let leftHandType = "iLeftHandType"
    /// The hand's type while the weapon is out, else 0 (`int32`). The jump, sprint, and
    /// stagger selectors read it.
    public static let rightHandEquipped = "iRightHandEquipped"
    public static let leftHandEquipped = "iLeftHandEquipped"
    /// Whether a hand may start a cast. Real.
    public static let leftCastReady = "bMLh_Ready"
    public static let rightCastReady = "bMRh_Ready"
    /// 1 while a drawn hand holds magic, else 0 (`int32`).
    public static let magicEquipped = "iMagicEquipped"

    /// Every variable the combat loop writes: the struck player's recoil, and an NPC's
    /// drawn hands.
    public static let loopVariables = [
        recoilMagnitude, staggerMagnitude, rightHandEquipped, leftHandEquipped, magicEquipped
    ]

    /// Every variable the melee runtime writes, in write order.
    public static let variables = [
        isAttacking, isBlocking, isStaggering,
        staggerMagnitude, weaponSpeedMult,
        rightHandType, leftHandType
    ]
}
