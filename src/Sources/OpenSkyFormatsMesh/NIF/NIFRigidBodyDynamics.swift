// The inertial tail of a Skyrim rigid body. Each enum keeps its raw byte, so
// an unknown value survives. Layout: docs/skyrim/formats/nif-rigid-body.md.

import Foundation
public import simd

/// The motion byte by the game's own numbers, which are not the names of nif.xml
/// `hkMotionType` (docs/skyrim/formats/nif-rigid-body.md). The game holds a body with any
/// other number fixed.
nonisolated public enum NIFMotionSystem: UInt8, CaseIterable, Sendable {
    case dynamic = 1
    case sphereInertia = 2
    case boxInertia = 3
    case keyframed = 4
    case fixed = 5
    case thinBox = 6
    case character = 7

    /// True where the body is integrated from forces rather than driven by
    /// animation or nailed to the world.
    var isSimulated: Bool {
        switch self {
        case .dynamic, .sphereInertia, .boxInertia, .thinBox, .character: true
        case .keyframed, .fixed: false
        }
    }
}

/// nif.xml `hkQualityType`: collision priority the solver gives the body.
nonisolated enum NIFCollisionQuality: UInt8, CaseIterable, Sendable {
    case invalid = 0
    case fixed = 1
    case keyframed = 2
    case debris = 3
    case moving = 4
    case critical = 5
    case bullet = 6
    case user = 7
    case character = 8
    case keyframedReport = 9
}

/// nif.xml `hkDeactivatorType`.
nonisolated enum NIFDeactivatorType: UInt8, CaseIterable, Sendable {
    case invalid = 0
    case never = 1
    case spatial = 2
}

/// nif.xml `hkSolverDeactivation`.
nonisolated public enum NIFSolverDeactivation: UInt8, CaseIterable, Sendable {
    case invalid = 0
    case off = 1
    case low = 2
    case medium = 3
    case high = 4
    case max = 5
}

/// The simulation half of `bhkRigidBodyCInfo2010`. `centerOfMass` is in engine
/// units; mass, inertia, damping, and velocity limits stay in Havok SI units,
/// because the physics step picks its own units.
nonisolated public struct NIFRigidBodyDynamics: Sendable, BitwiseCopyable {
    /// Kilograms. Zero means immovable even where the motion system is dynamic.
    public let mass: Float
    /// kg m^2, symmetric. nif.xml stores 3x4 rows with an unused fourth
    /// column; read as rows and transposed here so it applies to column
    /// vectors, the same convention as `NIFObjectPrefix.rotation`.
    public let inertiaTensor: float3x3
    /// Engine units, body-local.
    public let centerOfMass: SIMD3<Float>
    /// Metres per second, body-local. Vanilla static geometry stores zero.
    let linearVelocity: SIMD3<Float>
    /// Radians per second.
    let angularVelocity: SIMD3<Float>
    /// Fraction of linear velocity removed per second.
    public let linearDamping: Float
    /// Fraction of angular velocity removed per second.
    public let angularDamping: Float
    let timeFactor: Float
    public let gravityFactor: Float
    public let friction: Float
    let rollingFrictionMultiplier: Float
    public let restitution: Float
    /// Metres per second.
    public let maxLinearVelocity: Float
    /// Radians per second.
    public let maxAngularVelocity: Float
    /// Metres of penetration the solver is allowed to tolerate.
    let penetrationDepth: Float
    /// Raw `hkMotionType` byte; `motionSystem` names it where the value is known.
    let rawMotionSystem: UInt8
    let rawDeactivatorType: UInt8
    let rawSolverDeactivation: UInt8
    let rawQualityType: UInt8

    var motionSystem: NIFMotionSystem? {
        NIFMotionSystem(rawValue: rawMotionSystem)
    }

    var deactivatorType: NIFDeactivatorType? {
        NIFDeactivatorType(rawValue: rawDeactivatorType)
    }

    /// Whether the body may come to rest. The game reads the byte as a switch
    /// (docs/skyrim/physics/rest.md#which-bodies-rest-together).
    public var mayRest: Bool {
        rawDeactivatorType != 0
    }

    public var solverDeactivation: NIFSolverDeactivation? {
        NIFSolverDeactivation(rawValue: rawSolverDeactivation)
    }

    var qualityType: NIFCollisionQuality? {
        NIFCollisionQuality(rawValue: rawQualityType)
    }

    /// A body physics should integrate: a known simulated motion system with
    /// a positive finite mass. An unknown motion byte is not simulated, so a
    /// modded or future value degrades to static rather than to nonsense.
    public var isSimulated: Bool {
        (motionSystem?.isSimulated ?? false) && hasMass
    }

    public var hasMass: Bool {
        mass > 0 && mass.isFinite
    }

    /// A body `SetMotionType` can make simulate. The game keeps no mass for a body whose
    /// motion number it does not know.
    public var canBecomeDynamic: Bool {
        motionSystem != nil && hasMass
    }

    public static let boxMotion = Int32(NIFMotionSystem.boxInertia.rawValue)

    /// The motion number of the body while it moves freely. A plain dynamic body, and one
    /// that a script makes dynamic, picks its number by its inertia.
    public var movingMotionNumber: Int32 {
        if let motionSystem, motionSystem != .dynamic, motionSystem.isSimulated {
            return Int32(motionSystem.rawValue)
        }
        let inertia = SIMD3(
            inertiaTensor.columns.0.x, inertiaTensor.columns.1.y, inertiaTensor.columns.2.z
        )
        return simd_reduce_min(inertia) > 0.8 * simd_reduce_max(inertia)
            ? Int32(NIFMotionSystem.sphereInertia.rawValue) : Self.boxMotion
    }

    /// A phantom has no mass and a fixed motion: physics never moves it.
    static let phantom = NIFRigidBodyDynamics(
        mass: 0, inertiaTensor: float3x3(0), centerOfMass: .zero, linearVelocity: .zero,
        angularVelocity: .zero, linearDamping: 0, angularDamping: 0, timeFactor: 1,
        gravityFactor: 0,
        friction: 0, rollingFrictionMultiplier: 0, restitution: 0, maxLinearVelocity: 0,
        maxAngularVelocity: 0, penetrationDepth: 0, rawMotionSystem: NIFMotionSystem.fixed.rawValue,
        rawDeactivatorType: 0, rawSolverDeactivation: 0,
        rawQualityType: NIFCollisionQuality.fixed.rawValue
    )
}
