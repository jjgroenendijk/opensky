import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyWorldState
public import simd

/// One cut head in flight or at rest.
nonisolated public struct SeveredHead: Sendable {
    /// The human head's ball, for a skeleton that gives the head no body of its own
    /// (docs/skyrim/physics/ragdoll.md#decapitation).
    static let humanBody = DynamicBodyDefinition(
        volumes: [.radial(first: .zero, second: .zero, radius: 8.587)], mass: 4,
        friction: 0.8, restitution: 0.8, damping: (linear: 0.1, angular: 0.25)
    )
    /// Speed at the cut, in engine units per second.
    public static let launchSpeed: Float = 250
    /// Turn at the cut, in radians per second, about the line of the throw
    /// (docs/skyrim/physics/ragdoll.md#decapitation).
    public static let launchSpin: Float = 3.57

    public private(set) var body: DynamicBody
    /// Set once the resting place is in the death state, so it is written once.
    public var isRestRecorded = false
    /// Each bone at the cut, in the frame of the head bone.
    let bonesInHead: [String: float4x4]
    /// The head bone in the frame the body was built in.
    private let boneInBuild: float4x4
    private var accumulatedTime: Float = 0

    /// The head cut from `pose` at bone `node`, with the skeleton's own body of that bone in
    /// `bone`. `launch` is the way it flies; nil drops
    /// the head without a push, as when a cut body loads again. A `rest` puts it there.
    public init?(
        key: ReferenceKey,
        cell: CellSceneLocation,
        node: String,
        pose: [String: float4x4],
        actorToWorld: float4x4,
        bone: RagdollBoneDefinition? = nil,
        launch: SIMD3<Float>? = nil,
        rest: ReferenceTransformOverride? = nil
    ) {
        guard let local = pose[node] else { return nil }
        let start = Self.rigidFrame(of: actorToWorld * local)
        boneInBuild = bone.map { Self.rigidFrame(of: $0.bindBoneMatrix) }
            ?? matrix_identity_float4x4
        let place = rest.map {
            Self.rigidFrame(of: MatrixMath.placement(
                position: $0.position, rotation: $0.rotation, scale: 1
            ))
        } ?? start
        let origin = place * boneInBuild.inverse
        var body = DynamicBody(
            key: key, reference: FormID(0), cell: cell,
            definition: bone?.body ?? Self.humanBody,
            originPosition: Self.xyz(origin.columns.3), orientation: simd_quatf(origin)
        )
        if let launch, simd_length_squared(launch) > 1e-6 {
            let direction = simd_normalize(launch)
            body.linearVelocity = direction * Self.launchSpeed
            body.angularVelocity = direction * Self.launchSpin
        }
        if rest != nil {
            body.isSleeping = true
            isRestRecorded = true
        }
        self.body = body
        let toHead = (actorToWorld.inverse * start).inverse
        bonesInHead = pose.mapValues { toHead * $0 }
    }

    /// Steps the body in whole fixed steps, as dynamic bodies do.
    public mutating func advance(by frameTime: Float, world: DynamicStepWorld) {
        body.advance(by: frameTime, carry: &accumulatedTime, world: world)
    }

    /// The head bone in the world. The body turns about its own centre, which is beside it.
    public var boneFrame: float4x4 {
        MatrixMath.translation(body.originPosition) * float4x4(body.orientation) * boneInBuild
    }

    /// Where the head lies, for the death state.
    public var restTransform: ReferenceTransformOverride {
        let frame = boneFrame
        return ReferenceTransformOverride(
            position: Self.xyz(frame.columns.3),
            rotation: MatrixMath.eulerAngles(of: simd_quatf(frame))
        )
    }

    /// The bone matrices that draw the head where its body is, in the actor's frame.
    public func bonePose(actorToWorld: float4x4) -> [String: float4x4] {
        let frame = actorToWorld.inverse * boneFrame
        return bonesInHead.mapValues { frame * $0 }
    }

    /// `matrix` without its scale, so the body turns as the bone does.
    static func rigidFrame(of matrix: float4x4) -> float4x4 {
        func axis(_ column: SIMD4<Float>) -> SIMD4<Float> {
            let length = simd_length(xyz(column))
            return length > 1e-6 ? SIMD4(xyz(column) / length, 0) : SIMD4(0, 0, 0, 0)
        }
        var frame = float4x4(columns: (
            axis(matrix.columns.0), axis(matrix.columns.1), axis(matrix.columns.2),
            matrix.columns.3
        ))
        if frame.columns.0 == .zero || frame.columns.1 == .zero || frame.columns.2 == .zero {
            frame = float4x4(columns: (
                SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), matrix.columns.3
            ))
        }
        return frame
    }

    private static func xyz(_ vector: SIMD4<Float>) -> SIMD3<Float> {
        SIMD3(vector.x, vector.y, vector.z)
    }
}
