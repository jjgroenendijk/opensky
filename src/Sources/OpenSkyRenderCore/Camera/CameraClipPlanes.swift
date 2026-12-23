/// The distances between which a camera sees, in game units.
nonisolated public struct CameraClipPlanes: Equatable, Sendable {
    public var near: Float
    public var far: Float

    public init(near: Float, far: Float) {
        self.near = near
        self.far = far
    }
}
