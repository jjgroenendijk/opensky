public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyPhysics

/// What the world adapters use of `HazardWorldAdapter`.
public protocol HazardWorldPort: AnyObject {
    func hazardCandidates() -> [MeleeTarget]
    var store: HazardStore? { get }
    /// The hazard `key` names, resolved from the store.
    func hazardSpec(for key: ReferenceKey) -> HazardSpec?
    /// The model, light, and sound of a hazard of `key`.
    func hazardLook(for key: ReferenceKey) -> HazardLook?
    /// The ground a hazard at `position` drops to.
    func groundHit(below position: SIMD3<Float>) -> ShapeSweepHit?
}
