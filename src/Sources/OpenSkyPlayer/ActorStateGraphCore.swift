// The pure rules behind the actor-state graph inputs: which `iState` the player is
// in, and every input value for one step. The app fills `ActorStateGraphInputs` from
// combat, magic, and the camera; the locomotion bridge writes the result.

import Foundation
import OpenSkyBehavior
import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

/// What the other game systems report about the player for one step.
nonisolated public struct ActorStateGraphInputs: Equatable, Sendable {
    public var weaponDrawn = false
    public var isAttacking = false
    public var isPowerAttacking = false
    public var isBlocking = false
    public var isBowDrawn = false
    /// The `iRightHandType` encoding (docs/skyrim/combat/graph-names.md).
    public var rightHandType: Int32 = 0
    public var leftHandType: Int32 = 0
    /// The numbers of the last completed draw, which the drawn-hand variables keep.
    public var heldRightHandType: Int32 = 0
    public var heldLeftHandType: Int32 = 0
    /// The race has the `IsBeastRace` keyword.
    public var isBeastRace = false
    /// The player's weight, 0 (thin) to 100 (heavy).
    public var weight: Float = 50
    /// The player swims, so a get-up uses the swimming pose matcher.
    var swimming = false
    public var castingLeft = false
    public var castingRight = false
    /// The player holds the shout key and may shout.
    public var wantsVoice = false
    /// The Head tracking setting.
    public var headTracking = true
    public var cameraPosition = SIMD3<Float>()
    /// A point along the view, world space.
    public var lookTarget = SIMD3<Float>()
    /// A look target that replaces the view's, such as the race menu's head look.
    public var lookTargetOverride: SIMD3<Float>?
    /// Radians, positive looks up.
    public var cameraPitch: Float = 0
    /// The player sits on a mount, and whether the mount sprints. Nil on foot.
    public var riding: RiderGait?
    /// The graph tags the drunk state: `DrunkStart` reached `MT_Drunk`.
    public var isDrunk = false
    /// The perk state the graph tags: the Ranger bow draw or the Block Runner guard,
    /// which `bPerkQuickShot` and `bPerkShieldCharge` choose. Nil otherwise.
    public var taggedPerkState: ActorGraphState?

    public init() {}

    /// How far ahead of the camera the look target sits. Ours; no setting names it.
    public static let lookDistance: Float = 1024

    /// Places the camera and the look target from one camera pose.
    public mutating func setCamera(position: SIMD3<Float>, forward: SIMD3<Float>, pitch: Float) {
        cameraPosition = position
        lookTarget = position + forward * Self.lookDistance
        cameraPitch = pitch
    }
}

/// How the mount under the player moves, as `iState` sees it.
nonisolated public enum RiderGait: Equatable, Sendable {
    case riding
    case sprinting
}

nonisolated public enum ActorStateGraphCore: Sendable {
    /// The state `iState` reports. The order is ours: riding wins over everything, an
    /// attack over a guard, a guard over a drawn bow, a cast over drunk, and drunk over
    /// movement. A guard or a drawn bow takes the perk state the graph tags. Bleedout
    /// has no step yet.
    static func state(
        for inputs: ActorStateGraphInputs, gait: LocomotionGait
    ) -> ActorGraphState {
        if let riding = inputs.riding {
            return riding == .sprinting ? .horseSprint : .npcHorse
        }
        let twoHanded = inputs.rightHandType == 5 || inputs.rightHandType == 6
        if inputs.isAttacking {
            if inputs.isPowerAttacking {
                return .npcPowerAttacking
            }
            return twoHanded ? .npcAttacking2H : .npcAttacking
        }
        if inputs.isBlocking {
            return inputs.taggedPerkState == .npcBlockingShieldCharge
                ? .npcBlockingShieldCharge : .npcBlocking
        }
        if inputs.isBowDrawn {
            return inputs.taggedPerkState == .npcBowDrawnQuickShot
                ? .npcBowDrawnQuickShot : .npcBowDrawn
        }
        if inputs.castingLeft || inputs.castingRight {
            return .npcMagicCasting
        }
        if inputs.isDrunk {
            return .npcDrunk
        }
        switch gait {
        case .sprint: return .npcSprinting
        case .sneak: return .npcSneaking
        default: break
        }
        guard inputs.weaponDrawn else { return .npcDefault }
        return drawnState(rightHandType: inputs.rightHandType)
    }

    private static func drawnState(rightHandType: Int32) -> ActorGraphState {
        switch rightHandType {
        case 1 ... 4: .npc1HM
        case 5, 6: .npc2HM
        case 7, 12: .npcBow
        case 8, 9: .npcMagic
        default: .npcDefault
        }
    }

    /// Every input for one step, in `ActorStateGraphNames.inputs` order. `iState` is
    /// left out when the graph declares no constant for the state.
    static func writes(
        _ inputs: ActorStateGraphInputs,
        sprintAllowed: Bool,
        wantsBlock: Bool,
        stateValue: Int32?
    ) -> [(name: String, value: BehaviorVariableValue)] {
        let casting = inputs.castingLeft || inputs.castingRight
        func drawn(_ handType: Int32) -> Int32 {
            inputs.weaponDrawn ? handType : 0
        }
        var writes: [(name: String, value: BehaviorVariableValue)] = [
            (ActorStateGraphNames.headTracking, .bool(inputs.headTracking)),
            (
                ActorStateGraphNames.targetLocation,
                .quad(SIMD4(inputs.lookTargetOverride ?? inputs.lookTarget, 0))
            ),
            (ActorStateGraphNames.cameraFromX, .real(inputs.cameraPosition.x)),
            (ActorStateGraphNames.cameraFromY, .real(inputs.cameraPosition.y)),
            (ActorStateGraphNames.cameraFromZ, .real(inputs.cameraPosition.z)),
            (ActorStateGraphNames.pitch, .real(inputs.cameraPitch)),
            (ActorStateGraphNames.sprintOK, .bool(sprintAllowed)),
            (ActorStateGraphNames.wantBlock, .int(wantsBlock ? 1 : 0)),
            (ActorStateGraphNames.wantCastLeft, .bool(inputs.castingLeft)),
            (ActorStateGraphNames.wantCastRight, .bool(inputs.castingRight)),
            (ActorStateGraphNames.wantCastVoice, .bool(inputs.wantsVoice)),
            (ActorStateGraphNames.inCastState, .real(casting ? 1 : 0)),
            (
                ActorStateGraphNames.combatStance,
                .int(MountGraphNames.combatStanceValue(inputs.weaponDrawn))
            ),
            (ActorStateGraphNames.rightHandEquipped, .int(drawn(inputs.heldRightHandType))),
            (ActorStateGraphNames.leftHandEquipped, .int(drawn(inputs.heldLeftHandType))),
            (ActorStateGraphNames.isBeastRace, .bool(inputs.isBeastRace)),
            (ActorStateGraphNames.getUpType, .int(getUpType(swimming: inputs.swimming))),
            (
                ActorStateGraphNames.weaponAdjust,
                .real(ActorGraphCore.weaponAdjust(weight: inputs.weight))
            )
        ]
        writes += attackTiming.map { ($0.name, .real($0.value)) }
        if let stateValue {
            writes.append((ActorStateGraphNames.state, .int(stateValue)))
        }
        return writes
    }

    /// The player's attack timing, as read from the reference game's player graph
    /// (docs/skyrim/animation/actor-state-graph.md#attack-timing). Constant for every attack.
    public static let attackTiming: [(name: String, value: Float)] = [
        (ActorStateGraphNames.attackPowerStartTime, 0.366_666_7),
        (ActorStateGraphNames.attackIntroLength, 0),
        (ActorStateGraphNames.attackComboStartFraction, 0.5)
    ]

    /// The game writes 1 when a get-up starts and 2 in deep water; 0, the reanimate pose
    /// matcher, is only the graph's start value.
    public static func getUpType(swimming: Bool) -> Int32 {
        swimming ? 2 : 1
    }

    /// The share of an actor's height that must be under water for a swimming get-up.
    public static let swimmingGetUpShare: Float = 0.875
    /// The ray down for ground below a ragdoll root reaches this share of the actor height.
    public static let getUpGroundProbeShare: Float = 0.5

    /// Whether a fallen actor gets up as a swimmer. Its body root counts first; else the
    /// ground at most half its height below the root. With water there, no ground counts as
    /// deep water.
    public static func getsUpSwimming(
        waterSurface: Float?, rootHeight: Float, actorHeight: Float, groundBelow: Float?
    ) -> Bool {
        func submerged(_ height: Float) -> Float {
            guard let waterSurface, waterSurface.isFinite, actorHeight > 0 else { return 0 }
            return min(1, max(0, waterSurface - height) / actorHeight)
        }
        if submerged(rootHeight) >= swimmingGetUpShare {
            return true
        }
        guard let groundBelow, groundBelow >= rootHeight - actorHeight / 2 else {
            return waterSurface?.isFinite == true
        }
        return submerged(groundBelow) >= swimmingGetUpShare
    }

    /// The readout name of an `iState` value: the constant that holds it, or the
    /// number alone when no constant does.
    static func stateName(of value: Int32, constants: [ActorGraphState: Int32]) -> String {
        let named = ActorGraphState.allCases.first { constants[$0] == value }
        return named.map { "\(value) (\($0.displayName))" } ?? String(value)
    }
}
