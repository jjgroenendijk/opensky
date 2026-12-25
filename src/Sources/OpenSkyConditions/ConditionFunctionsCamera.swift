// The camera condition functions that CPTH camera paths test: 391 `IsPC1stPerson`,
// 407 `GetVATSValue`, 515 to 518 `GetVATS...AreaFree`, and 522 and 523
// `GetVATS...TargetVisible`, from xEdit dev-4.1.6 Core/wbDefinitionsTES5.pas.
// Only 407 reads the shot being chosen; the others answer at any time. See
// docs/skyrim/scripting/condition-functions.md#free-room-and-kill-cameras.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyWorldState

/// The facts of one cinematic shot request: the attack and its target. The kill-cam coordinator
/// fills it per selection.
nonisolated public struct CameraConditionResolution: Equatable, Sendable {
    /// xEdit's VATS Action enum: 1 one-hand melee, 4 ranged, 11 player death.
    public var action: UInt32?
    public var weapon: FormID?
    /// xEdit's weapon animation type: 7 bow, 9 crossbow.
    public var weaponType: UInt32?
    /// The target's base form.
    public var targetBase: FormID?
    /// xEdit's projectile type: 0 missile, 2 beam, 6 arrow.
    public var projectileType: UInt32?
    /// Magic delivery and casting type, as the MGEF stores them.
    public var delivery: UInt32?
    public var castingType: UInt32?
    /// Units from attacker to target; paths ask for `>= 768`.
    public var targetDistance: Float?
    /// False when no kill camera runs, which makes `GetVATSValue` false.
    public var isAvailable = false

    public static let empty = CameraConditionResolution()

    public init() {}
}

nonisolated extension CameraConditionResolution: ConditionResolution {}

/// The view in use, and the free room around any loaded actor.
nonisolated public struct CameraRoomResolution: ConditionResolution {
    nonisolated public enum Side: Int, CaseIterable, Sendable {
        case right, left, back, front
    }

    /// Whether the player looks through the first-person camera. Nil with no session.
    public var playerIsFirstPerson: Bool?
    /// Units from the actor to the first hit on one side, nil for an actor that is not loaded.
    /// Conditions run on the main actor, as the whole simulation does.
    public var freeRoom: @MainActor @Sendable (_ actor: ReferenceKey, Side) -> Float? = { _, _ in
        nil
    }

    /// How far the actor may step to one side and still see the target.
    public var targetVisibleRoom: @MainActor @Sendable (
        _ actor: ReferenceKey, _ target: ReferenceKey, Side
    ) -> Float? = { _, _, _ in nil }

    public static let empty = CameraRoomResolution()

    public init() {}
}

nonisolated extension ConditionContext {
    public var camera: CameraConditionResolution {
        _read { yield self[resolution: CameraConditionResolution.self] }
        set { self[resolution: CameraConditionResolution.self] = newValue }
    }

    public var cameraRoom: CameraRoomResolution {
        _read { yield self[resolution: CameraRoomResolution.self] }
        set { self[resolution: CameraRoomResolution.self] = newValue }
    }
}

nonisolated extension ConditionFunctions {
    nonisolated public enum ConditionFunctionsCamera {
        public static func installCamera(_ registry: inout ConditionFunctionRegistry) {
            registry.register(ConditionFunction(
                index: 407, name: "GetVATSValue", parameter1: .integer, parameter2: .integer
            ) { call in
                let camera = call.context.camera
                guard camera.isAvailable else { return .failure(.unavailableData(.camera)) }
                guard let selector = VATSValue(rawValue: call.condition.parameter1.rawValue) else {
                    return .failure(.unresolvedParameter(407))
                }
                if selector == .targetDistance {
                    return .success(camera.targetDistance ?? 0)
                }
                return .success(
                    ConditionFunctions
                        .isTrue(
                            vatsValue(selector, camera) == call.condition.parameter2
                                .rawValue
                        )
                )
            })
            registry.register(ConditionFunction(index: 391, name: "IsPC1stPerson") { call in
                guard let isFirstPerson = call.context.cameraRoom.playerIsFirstPerson else {
                    return .failure(.unavailableData(.camera))
                }
                return .success(ConditionFunctions.isTrue(isFirstPerson))
            })
            for function in SideFunction.areaFree {
                register(function, &registry) { call, actor in
                    let room = call.context.cameraRoom
                    return MainActor.assumeIsolated { room.freeRoom(actor, function.side) }
                }
            }
            for function in SideFunction.targetVisible {
                register(function, &registry) { call, actor in
                    guard
                        !call.isKnownNonActor(actor),
                        let target = ConditionFunctions.referenceParameterKey(call)
                    else { return 0 }
                    let room = call.context.cameraRoom
                    return MainActor.assumeIsolated {
                        room.targetVisibleRoom(actor, target, function.side)
                    }
                }
            }
        }

        private static func vatsValue(
            _ selector: VATSValue,
            _ camera: CameraConditionResolution
        ) -> UInt32? {
            switch selector {
            case .targetDistance: nil
            case .weapon: camera.weapon?.rawValue
            case .target: camera.targetBase?.rawValue
            case .action: camera.action
            case .weaponType: camera.weaponType
            case .projectileType: camera.projectileType
            case .delivery: camera.delivery
            case .castingType: camera.castingType
            }
        }

        private static func register(
            _ function: SideFunction,
            _ registry: inout ConditionFunctionRegistry,
            value: @escaping @Sendable (ConditionCall, ReferenceKey) -> Float?
        ) {
            let entry = ConditionFunction(
                index: function.index,
                name: function.name,
                parameter1: .formID
            ) { call in
                let snapshot = call
                return call.referenceKey().flatMap { actor in
                    value(snapshot, actor).map { .success($0) }
                        ?? .failure(.unavailableData(.camera))
                }
            }
            registry.register(entry)
        }
    }
}

/// A camera condition function that asks about one side of the attacker.
nonisolated private struct SideFunction: Sendable {
    let index: UInt16
    let name: String
    let side: CameraRoomResolution.Side

    static let areaFree = [
        SideFunction(index: 515, name: "GetVATSRightAreaFree", side: .right),
        SideFunction(index: 516, name: "GetVATSLeftAreaFree", side: .left),
        SideFunction(index: 517, name: "GetVATSBackAreaFree", side: .back),
        SideFunction(index: 518, name: "GetVATSFrontAreaFree", side: .front)
    ]
    static let targetVisible = [
        SideFunction(index: 522, name: "GetVATSRightTargetVisible", side: .right),
        SideFunction(index: 523, name: "GetVATSLeftTargetVisible", side: .left)
    ]
}

nonisolated extension ConditionFunctions.ConditionFunctionsCamera {
    /// `GetVATSValue` members by xEdit's parameter-1 index.
    private enum VATSValue: UInt32 {
        case weapon = 0
        case target = 2
        case targetDistance = 4
        case action = 6
        case weaponType = 15
        case projectileType = 18
        case delivery = 19
        case castingType = 20
    }
}
