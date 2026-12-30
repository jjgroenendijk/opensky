// A trip of the player that the ridden mount and the last ridden horse may take part in
// (docs/skyrim/world/mount-travel.md).

nonisolated public struct MountTrip: Equatable, Sendable {
    /// Where the player arrives, always outdoors.
    public var position: SIMD3<Float>
    /// The heading the player arrives with, in radians clockwise from north.
    public var heading: Float
    /// The editor ID of the worldspace of `position`.
    public var worldspace: String
    /// The player chose the marker on the map, so a dragon in the air arrives in the air.
    public var isFromMap: Bool

    public init(
        position: SIMD3<Float>, heading: Float, worldspace: String, isFromMap: Bool = true
    ) {
        self.position = position
        self.heading = heading
        self.worldspace = worldspace
        self.isFromMap = isFromMap
    }
}
