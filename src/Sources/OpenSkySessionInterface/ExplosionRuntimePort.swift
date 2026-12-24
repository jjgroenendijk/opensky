public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// What the world adapters use of `ExplosionRuntime`.
public protocol ExplosionRuntimePort: AnyObject {
    @discardableResult func detonate(
        _ spec: ExplosionSpec,
        at position: SIMD3<Float>,
        cause: ExplosionCause,
        origin: ExplosionOrigin
    ) -> ExplosionReport
    @discardableResult func throwDebris(
        _ key: ReferenceKey, at position: SIMD3<Float>, scale: Float, count: Int
    ) -> Int
    func spec(itemLink id: FormID?) -> ExplosionSpec?
    /// The explosion a projectile carries, with the size its launch gave it.
    func spec(of profile: ProjectileProfile) -> ExplosionSpec?
    func spec(for key: ReferenceKey) -> ExplosionSpec?

    func advance(_ seconds: Float)
    var debris: [DebrisPiece] { get }
    /// The newest detonations, oldest first, for the readout.
    var reports: [ExplosionReport] { get }
    var itemPlugin: String { get }
}

/// The default arguments a protocol requirement cannot carry.
extension ExplosionRuntimePort {
    @discardableResult public func detonate(
        _ spec: ExplosionSpec,
        at position: SIMD3<Float>,
        cause: ExplosionCause
    ) -> ExplosionReport {
        detonate(spec, at: position, cause: cause, origin: ExplosionOrigin())
    }
}
