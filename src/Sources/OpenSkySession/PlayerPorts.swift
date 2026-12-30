public import OpenSkyPlayer
public import OpenSkyRenderCore
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface

extension ActorStateGraphInputs: ActorStateGraphInputsPort {}
extension LocomotionBridge: LocomotionBridgePort {}
extension LocomotionStatus: LocomotionStatusPort {}
extension MountCoordinator: MountPort {}
extension PlayerBody: PlayerBodyPort {
    public var clothAnimation: (any RenderAnimation)? {
        cloth
    }
}

extension PlayerCoordinator: PlayerPort {}
extension PlayerFirstPersonRig: PlayerFirstPersonRigPort {}
extension PlayerMountDrive: PlayerMountDrivePort {}
extension RiddenDragonOrders: RiddenDragonOrdersPort {
    public var waitingOrder: RiddenDragonOrder? {
        travel.waiting
    }

    public var isFlightMarked: Bool {
        travel.isFlightMarked
    }

    public var travelPoint: SIMD3<Float> {
        travel.point
    }
}

extension TalkTargetingSeam: TalkTargetingSeamPort {}
extension WalkController: WalkPort {}
