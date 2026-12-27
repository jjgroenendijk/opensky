import Foundation
import OpenSkyBehavior
import OpenSkyFormatsAnimation
import OpenSkyFormatsMesh
import OpenSkyGameData

/// One particle system of a placed object now.
nonisolated public struct ObjectParticleRow: Equatable, Sendable {
    public let system: String
    public let count: Int
    /// The shader's own opacity, before the particles' colours.
    public let opacity: Float
    /// The middle of the live particles; nil while none lives.
    public let centre: SIMD3<Float>?

    public init(system: String, count: Int, opacity: Float, centre: SIMD3<Float>?) {
        self.system = system
        self.count = count
        self.opacity = opacity
        self.centre = centre
    }
}

/// One line of the object animation readout.
nonisolated public struct ObjectAnimationRow: Equatable, Sendable {
    public let reference: UInt32
    public let project: String
    public let events: [String]
    public let activeState: String?
    /// Every active state, outermost first; a blend runs several machines at once.
    public var activeStates: [String] = []
    /// True while a clip the graph reached is still loading, so the pose holds.
    public var isWaitingForClip = false
    public var particles: [ObjectParticleRow] = []

    public init(reference: UInt32, project: String, events: [String], activeState: String?) {
        self.reference = reference
        self.project = project
        self.events = events
        self.activeState = activeState
    }
}
