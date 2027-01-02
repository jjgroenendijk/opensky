import Foundation
public import OpenSkyFormatsESM

/// One trap body touching one actor, as the trap events report it. Lengths are Havok metres.
nonisolated public struct PapyrusTrapHit: Equatable, Sendable {
    public enum Moment: Equatable, Sendable {
        /// The first contact: `OnTrapHitStart`.
        case start
        /// The contact lasts: `OnTrapHit`.
        case again
    }

    public let target: ReferenceKey
    public let moment: Moment
    public let velocity: SIMD3<Float>
    public let position: SIMD3<Float>
    /// The Havok material number of the touched part; 0 is none.
    public let material: Int32
    public let motionType: Int32
    /// `abInitialHit`.
    public let isInitial: Bool

    public init(
        target: ReferenceKey, moment: Moment, velocity: SIMD3<Float>, position: SIMD3<Float>,
        material: Int32 = 0, motionType: Int32 = 0, isInitial: Bool = false
    ) {
        self.target = target
        self.moment = moment
        self.velocity = velocity
        self.position = position
        self.material = material
        self.motionType = motionType
        self.isInitial = isInitial
    }
}
