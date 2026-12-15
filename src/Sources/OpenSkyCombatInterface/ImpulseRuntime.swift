import Foundation
public import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

/// One push, splash, or physics hit, kept for the readout.
nonisolated public enum ImpulseEvent: Equatable, Sendable {
    case knock(ReferenceKey, speed: Float, knockdown: Bool, cause: ImpulseCause)
    case push(ReferenceKey, impulse: Float, cause: ImpulseCause)
    case splash(SplashEvent)
    /// A living actor fell into water.
    case actorSplash(ActorSplash)
    /// A fast body hit an actor or a destructible object.
    case physicsDamage(body: ReferenceKey, struck: ReferenceKey, damage: Float)
    case collision(BodyCollision)
}

/// What set a push off, for the readout.
nonisolated public enum ImpulseCause: String, Equatable, Sendable {
    case melee, ranged, explosion, projectile, cone, water, debug
}
