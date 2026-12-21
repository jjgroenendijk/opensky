public import OpenSkyFormatsESM
import simd

/// Where a sandbox may look for furniture, and which kinds it may use.
nonisolated public struct SandboxSeatRequest: Equatable, Sendable {
    public let center: SIMD3<Float>
    public let radius: Float
    /// Below and above the centre, as `fSandboxCylinderBottom` and `...Top`.
    public let height: ClosedRange<Float>
    /// Allow Sitting: sit and lean seats.
    public let sits: Bool
    /// Allow Sleeping: beds.
    public let sleeps: Bool
    /// Allow Special Furniture: crafting stations and the like.
    public let usesSpecialFurniture: Bool
    /// Allow Eating: an actor also eats on a chair.
    public var eats = false
    /// Allow Idle Markers.
    public var usesIdleMarkers = false
    /// The next idle marker is at least this far from the one the actor left.
    public var markerStep: Float = 0

    public init(
        center: SIMD3<Float>, radius: Float, height: ClosedRange<Float>,
        sits: Bool, sleeps: Bool, usesSpecialFurniture: Bool
    ) {
        self.center = center
        self.radius = radius
        self.height = height
        self.sits = sits
        self.sleeps = sleeps
        self.usesSpecialFurniture = usesSpecialFurniture
    }

    /// Whether this sandbox may use the seat: inside the area, of an allowed type, and
    /// not on furniture that is Ignored By Sandbox.
    public func admits(_ seat: FurnitureSeat, isSpecial: Bool) -> Bool {
        let offset = seat.position - center
        guard
            simd_length(SIMD2(offset.x, offset.y)) <= radius,
            height.contains(offset.z),
            !seat.rules.ignoredBySandbox
        else { return false }
        guard !isSpecial else { return usesSpecialFurniture }
        return switch seat.animationType {
        case FurnitureSeat.sleepAnimation: sleeps
        case FurnitureSeat.sitAnimation: sits || eats
        default: sits
        }
    }
}

/// One thing in the area that a sandboxing actor could use now.
nonisolated public enum SandboxOffer: Equatable, Sendable {
    case seat(furniture: ReferenceKey, index: Int, animation: UInt16, isSpecial: Bool)
    case idleMarker(ReferenceKey, position: SIMD3<Float>)
}
