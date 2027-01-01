// Vehicles: a cart towed by its horse, riders sitting on the cart, and a rider on
// a horse's saddle (<https://ck.uesp.net/wiki/SetVehicle_-_Actor>,
// <https://ck.uesp.net/wiki/TetherToHorse_-_ObjectReference>).
// See docs/skyrim/world/vehicles.md.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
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
    /// How far above a towed follower or its carrier the ground search starts, so a road
    /// or bridge just above the last pose still counts and a roof above does not.
    static let groundSearchHeight: Float = 128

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

    /// `TetherToHorse`: the follower trails the carrier at the distance it has now.
    @discardableResult
    public mutating func tow(
        _ follower: ReferenceKey,
        by carrier: ReferenceKey,
        followerPose: ReferenceTransformOverride,
        carrierPose: ReferenceTransformOverride,
        ground: (SIMD3<Float>) -> Float? = { _ in nil }
    ) -> Bool {
        let cart = followerPose.position
        let hitch = carrierPose.position
        let flat = SIMD2(hitch.x - cart.x, hitch.y - cart.y)
        let length = simd_length(flat)
        guard length > 1 else {
            return attach(
                follower, to: carrier, followerPose: followerPose, carrierPose: carrierPose
            )
        }
        let heading = atan2(flat.x, flat.y)
        let cartGround = ground(cart + SIMD3(0, 0, Self.groundSearchHeight))
        let matrix = Self.matrix(followerPose)
        let forward = matrix.columns.1
        let tow = VehicleTow(
            length: length,
            orientation: float3x3(
                SIMD3(matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z),
                SIMD3(matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z),
                SIMD3(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z)
            ),
            linkHeading: atan2(forward.x, forward.y),
            linkSlope: Self.slope(
                from: cartGround, to: ground(hitch + SIMD3(0, 0, Self.groundSearchHeight)), length
            ),
            rise: cart.z - hitch.z,
            position: cart,
            heading: heading
        )
        return link(follower, to: carrier, seat: .towed(tow))
    }

    /// How far ahead of the cart's origin `TetherToHorse` puts the horse, on the cart's
    /// +Y axis (clean-room read of `SkyrimSE.exe`, 2026-11-07).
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

    /// The towed follower rests on these wheels from now on.
    mutating func setWheels(
        _ wheels: [SIMD2<Float>], bumps: [VehicleWheelBump] = [], for follower: ReferenceKey
    ) {
        guard case var .towed(tow)? = links[follower]?.seat else { return }
        tow.wheels = wheels
        tow.bumps = bumps.count == wheels.count ? bumps : []
        tow.up = nil
        tow.rest = nil
        tow.quietSeconds = 0
        links[follower]?.seat = .towed(tow)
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

    /// Every follower's live pose this frame. A towed follower moves along.
    /// `base` answers for a reference that follows nothing, such as the horse; `bone`
    /// gives a bone of a reference's live pose in its root frame. `clip` gives a rider's place
    /// in the paired clip it plays with its mount, from where the mount stood at the start.
    public mutating func advance(
        base: (ReferenceKey) -> ReferenceTransformOverride?,
        bone: (ReferenceKey, String) -> float4x4? = { _, _ in nil },
        ground: (SIMD3<Float>) -> Float? = { _ in nil },
        clip: [ReferenceKey: float4x4] = [:],
        dt: Float = 0
    ) -> [ReferenceKey: ReferenceTransformOverride] {
        withoutActuallyEscaping(base) { base in
            withoutActuallyEscaping(bone) { bone in
                withoutActuallyEscaping(ground) { ground in
                    var frame = Frame(base: base, bone: bone, ground: ground, clip: clip, dt: dt)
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
        let ground: (SIMD3<Float>) -> Float?
        let clip: [ReferenceKey: float4x4]
        /// Zero runs no dynamics: see `towDistance`.
        let dt: Float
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
        case var .towed(tow):
            result = Self.pull(&tow, hitch: carrier.columns.3, ground: frame.ground, dt: frame.dt)
            links[key]?.seat = .towed(tow)
        }
        frame.solved[key] = result
        return result
    }

    static func movedPose(
        _ tow: inout VehicleTow, hitch: SIMD4<Float>, ground: (SIMD3<Float>) -> Float?,
        dt: Float
    ) -> float4x4 {
        let previousHeading = tow.heading
        let distance = towDistance(&tow, hitch: hitch, ground: ground, dt: dt)
        let direction = SIMD2(sin(tow.heading), cos(tow.heading))
        let spot = SIMD2(hitch.x, hitch.y) - direction * distance
        tow.rolled += simd_dot(spot - SIMD2(tow.position.x, tow.position.y), direction)
        trail(&tow, front: spot, previousHeading: previousHeading)
        let top = max(tow.position.z, hitch.z) + groundSearchHeight
        let body = tow.bodyHeading ?? tow.heading
        let turn = MatrixMath.rotationZ(radians: -(body - tow.linkHeading))
        if let wheels = tow.wheels {
            let level = turn * VehicleWheels.levelled(tow.orientation)
            let rolled = tow.rolled
            if
                let rest = VehicleWheels.rest(
                    on: wheels, at: (spot, level), top: top,
                    previous: tow.up.map { (tow.position.z, $0) },
                    lifts: tow.bumps.map { $0.lift(rolled: rolled) }, ground: ground
                )
            {
                tow.position = SIMD3(spot.x, spot.y, rest.height)
                tow.up = lagged(tow.up, toward: rest.up, dt: dt)
                let tilt = float4x4(simd_quatf(from: SIMD3(0, 0, 1), to: tow.up ?? rest.up))
                return MatrixMath.translation(tow.position) * tilt * level
            }
        }
        let below = ground(SIMD3(spot.x, spot.y, top))
        // A cart's model starts at its origin (the prisoner carriage's bounds start at
        // z 0), so the origin rests on the ground, as the game's physics would set it.
        let height = below ?? hitch.z + tow.rise
        tow.position = SIMD3(spot.x, spot.y, height)
        let ahead = ground(SIMD3(hitch.x, hitch.y, hitch.z + groundSearchHeight))
        let tilt = slope(from: below, to: ahead, tow.length) - tow.linkSlope
        let right = SIMD3(direction.y, -direction.x, 0)
        let tilted = MatrixMath.rotation(radians: tilt, axis: right) * turn
        let orientation = tow.orientation
        let rotation = float4x4(
            SIMD4(orientation.columns.0, 0), SIMD4(orientation.columns.1, 0),
            SIMD4(orientation.columns.2, 0), SIMD4(0, 0, 0, 1)
        )
        return MatrixMath.translation(tow.position) * tilted * rotation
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

/// The carriage tilt the wheels give.
nonisolated extension VehicleCore {
    /// The carriage turns about 92 times less readily than its mass suggests, so its pitch
    /// and roll trail the wheels by about 0.1 to 0.3 s (docs/skyrim/world/cart-tow-rig.md).
    static let tiltLagSeconds: Float = 0.2

    static func lagged(
        _ up: SIMD3<Float>?,
        toward target: SIMD3<Float>,
        dt: Float
    ) -> SIMD3<Float> {
        guard let up, dt > 0 else { return target }
        let share = 1 - exp(-dt / tiltLagSeconds)
        return simd_normalize(up + (target - up) * share)
    }

    static func slope(from low: Float?, to high: Float?, _ length: Float) -> Float {
        guard let low, let high, length > 0 else { return 0 }
        return atan2(high - low, length)
    }
}
