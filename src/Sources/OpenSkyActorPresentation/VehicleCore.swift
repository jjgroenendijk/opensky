// Vehicles: a cart towed by its horse, riders sitting on the cart, and a rider on
// a horse's saddle (<https://ck.uesp.net/wiki/SetVehicle_-_Actor>,
// <https://ck.uesp.net/wiki/TetherToHorse_-_ObjectReference>).
// See docs/skyrim/world/vehicles.md.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyPhysics
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

nonisolated public struct VehicleCore: Equatable, Sendable {
    /// The cart exit idles send this when the rider stands beside the cart, which
    /// takes it off the vehicle. See docs/skyrim/world/vehicles.md.
    public static let exitEvent = "ExitCartEnd"
    public static let exitBeginEvent = "ExitCartBegin"
    /// A chain longer than this is a loop in plugin or script data.
    private static let maximumDepth = 8
    /// How far above a follower the ground search starts, so a floor just above it still counts
    /// and a roof does not.
    static let groundSearchHeight: Float = 128
    /// The bone of the carrier that pulls a towed follower.
    static let towingBone = CartRig.horseBone

    public private(set) var links: [ReferenceKey: VehicleLink] = [:]
    /// Riders `SetVehicle` seated, which draw at root scale 1. The player keeps its scale.
    public private(set) var unscaledRiders: Set<ReferenceKey> = []
    /// Riders `SetVehicle` linked. Only this link lets the player's input through a fade;
    /// a horse saddle or a towed cart does not count (docs/skyrim/camera/vehicle-camera.md).
    public private(set) var boardedRiders: Set<ReferenceKey> = []

    public init() {}

    /// Rider to mount, for each follower on a saddle bone or getting off one. A cart passenger
    /// rides no mount.
    public var mounts: [ReferenceKey: ReferenceKey] {
        links.compactMapValues { link in
            switch link.seat {
            case .bone, .clip: link.carrier
            case .fixed, .towed: nil
            }
        }
    }

    /// Keeps the follower's current offset to the carrier. False when the link would
    /// make a loop.
    @discardableResult
    public mutating func attach(
        _ follower: ReferenceKey,
        to carrier: ReferenceKey,
        followerPose: ReferenceTransformOverride,
        carrierPose: ReferenceTransformOverride
    ) -> Bool {
        let offset = Self.matrix(carrierPose).inverse * Self.matrix(followerPose)
        return link(follower, to: carrier, seat: .fixed(offset))
    }

    /// `SetVehicle`: a rider's root sits on the vehicle's root, and its seat idle
    /// moves the body into its seat.
    @discardableResult
    public mutating func board(_ rider: ReferenceKey, on vehicle: ReferenceKey) -> Bool {
        guard link(rider, to: vehicle, seat: .fixed(matrix_identity_float4x4)) else { return false }
        boardedRiders.insert(rider)
        if rider != .player {
            unscaledRiders.insert(rider)
        }
        return true
    }

    /// Seats `rider` on a bone of `carrier`, facing the way the carrier faces.
    @discardableResult
    public mutating func seat(
        _ rider: ReferenceKey, on carrier: ReferenceKey, bone: String
    ) -> Bool {
        link(rider, to: carrier, seat: .bone(bone))
    }

    /// `TetherToHorse`: the carrier pulls the follower from where it stands now.
    @discardableResult
    public mutating func tow(
        _ follower: ReferenceKey, by carrier: ReferenceKey,
        followerPose: ReferenceTransformOverride
    ) -> Bool {
        link(follower, to: carrier, seat: .towed(Self.matrix(followerPose)))
    }

    /// How far ahead of the cart's origin `TetherToHorse` puts the horse, on the cart's
    /// +Y axis (docs/skyrim/world/cart-tow-rig.md).
    public static let hitchDistance: Float = 200

    /// The horse's pose once hitched: ahead of the cart, with the cart's heading.
    public static func hitchedPose(
        of horse: ReferenceTransformOverride, ahead cart: ReferenceTransformOverride
    ) -> ReferenceTransformOverride {
        let heading = cart.rotation.z
        let ahead = SIMD2(sin(heading), cos(heading)) * hitchDistance
        return ReferenceTransformOverride(
            position: SIMD3(cart.position.x + ahead.x, cart.position.y + ahead.y, horse.position.z),
            rotation: SIMD3(horse.rotation.x, horse.rotation.y, heading),
            scale: horse.scale
        )
    }

    private mutating func link(
        _ follower: ReferenceKey, to carrier: ReferenceKey, seat: VehicleSeat
    ) -> Bool {
        guard follower != carrier, !carries(follower, carrier) else { return false }
        links[follower] = VehicleLink(carrier: carrier, seat: seat)
        unscaledRiders.remove(follower)
        boardedRiders.remove(follower)
        return true
    }

    /// The paired clip that takes `rider` on or off `mount` places it from now on. It stays at
    /// `pose` until the clip runs.
    @discardableResult
    mutating func followClip(
        _ rider: ReferenceKey, on mount: ReferenceKey, from pose: ReferenceTransformOverride
    ) -> Bool {
        let start = MatrixMath.actorPlacement(
            position: pose.position, rotation: pose.rotation, scale: 1
        )
        return link(rider, to: mount, seat: .clip(VehicleClipSeat(pose: start)))
    }

    public mutating func detach(_ follower: ReferenceKey) {
        links[follower] = nil
        unscaledRiders.remove(follower)
        boardedRiders.remove(follower)
    }

    /// Every follower's live pose this frame. `tow` moves a towed follower.
    /// `base` answers for a reference that follows nothing, such as the horse; `bone`
    /// gives a bone of a reference's live pose in its root frame. `clip` gives a rider's place
    /// in the paired clip it plays with its mount, from where the mount stood at the start.
    public mutating func advance(
        base: (ReferenceKey) -> ReferenceTransformOverride?,
        bone: (ReferenceKey, String) -> float4x4? = { _, _ in nil },
        tow: (VehicleTowFrame) -> float4x4 = { $0.pose },
        clip: [ReferenceKey: float4x4] = [:]
    ) -> [ReferenceKey: ReferenceTransformOverride] {
        withoutActuallyEscaping(base) { base in
            withoutActuallyEscaping(bone) { bone in
                withoutActuallyEscaping(tow) { tow in
                    var frame = Frame(base: base, bone: bone, tow: tow, clip: clip)
                    for follower in links.keys.sorted() {
                        _ = pose(of: follower, frame: &frame, depth: 0)
                    }
                    var poses: [ReferenceKey: ReferenceTransformOverride] = [:]
                    for (key, matrix) in frame.solved where links[key] != nil {
                        poses[key] = transform(of: key, matrix)
                    }
                    return poses
                }
            }
        }
    }

    nonisolated private struct Frame {
        let base: (ReferenceKey) -> ReferenceTransformOverride?
        let bone: (ReferenceKey, String) -> float4x4?
        let tow: (VehicleTowFrame) -> float4x4
        let clip: [ReferenceKey: float4x4]
        var solved: [ReferenceKey: float4x4] = [:]
    }

    private mutating func pose(
        of key: ReferenceKey, frame: inout Frame, depth: Int
    ) -> float4x4? {
        if let known = frame.solved[key] {
            return known
        }
        guard let link = links[key] else {
            let base = frame.base(key).map { matrix(of: key, $0) }
            frame.solved[key] = base
            return base
        }
        guard
            depth < Self.maximumDepth,
            let carrier = pose(of: link.carrier, frame: &frame, depth: depth + 1)
        else { return nil }
        let result: float4x4
        switch link.seat {
        case let .fixed(offset):
            result = carrier * offset
        case let .bone(name):
            let bone = frame.bone(link.carrier, name) ?? matrix_identity_float4x4
            result = Self.saddled(key, carrier: carrier, bone: bone)
        case var .clip(seat):
            if let place = frame.clip[key] {
                let start = seat.mountStart ?? carrier
                seat.mountStart = start
                seat.pose = start * place
                links[key]?.seat = .clip(seat)
            }
            result = seat.pose
        case let .towed(pose):
            result = frame.tow(VehicleTowFrame(
                follower: key, pose: pose,
                bone: frame.bone(link.carrier, Self.towingBone).map { carrier * $0 }
            ))
            links[key]?.seat = .towed(result)
        }
        frame.solved[key] = result
        return result
    }

    /// True when `follower` is somewhere above `carrier` in its chain.
    private func carries(_ follower: ReferenceKey, _ carrier: ReferenceKey) -> Bool {
        var current = links[carrier]?.carrier
        var depth = 0
        while let next = current, depth < Self.maximumDepth {
            if next == follower {
                return true
            }
            current = links[next]?.carrier
            depth += 1
        }
        return false
    }
}

nonisolated extension VehicleCore {
    public static func matrix(_ pose: ReferenceTransformOverride) -> float4x4 {
        MatrixMath.placement(position: pose.position, rotation: pose.rotation, scale: 1)
    }

    static func transform(_ matrix: float4x4) -> ReferenceTransformOverride {
        ReferenceTransformOverride(
            position: SIMD3(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z),
            rotation: MatrixMath.eulerAngles(of: simd_quatf(rotation(of: matrix)))
        )
    }
}
