// Shared loading for the env-gated player-body suites: the install-backed
// graph, the assembled body, and the bridge that binds them.

import Foundation
import Metal
@testable import OpenSkyActorPresentation
@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyWorldInterface
import simd
import Testing

enum PlayerBodyFixture {
    /// The graph, the body, and the bridge feeding both, loaded from one
    /// install root.
    struct Assembled {
        let graph: PlayerBehaviorGraph
        let body: PlayerBody
        let bridge: LocomotionBridge
        let builder: CellSceneBuilder
        /// The arms the `_1stperson` graph poses, on the same bridge so both
        /// graphs see the same step.
        let arms: PlayerFirstPersonRig
    }

    /// How deep below the surface the injected swim plane sits. The launch cell
    /// is dry land, so the swim leg of the drive is exercised against a water
    /// height handed to the bridge rather than one read out of a WATR record.
    /// The graph, the gait resolution, and the body are the real ones; only the
    /// surface is synthetic, and it is called out here so nothing reads this as
    /// a claim about that cell's water.
    static let swimSurfaceDepth = SwimRule.swimSubmersion * PlayerCapsule.standard.height + 20

    @MainActor
    static func assemble(
        device: any MTLDevice,
        root: GameDataRoot,
        equipped: [FormID]? = nil
    ) throws -> Assembled {
        let vfs = VirtualFileSystem(root: root)
        let file = try ESMFile(url: root.dataURL.appending(path: "Skyrim.esm"))
        let textures = try TextureLibrary(fileSystem: vfs, device: device)
        let meshes = MeshLibrary(fileSystem: vfs, device: device, textures: textures)
        let builder = CellSceneBuilder(file: file, meshes: meshes, textures: textures)
        let graph = try PlayerBehaviorGraph.load(fileSystem: vfs)
        let bridge = LocomotionBridge(
            configuration: PlayerMovementConfiguration.resolve(
                store: GameSettingLoader.load(root: root, baseFile: file),
                movementTypes: MovementTypeLoader.load(root: root, baseFile: file)
            ),
            graph: graph.instance
        )
        let firstPersonGraph = try PlayerBehaviorGraph.load(
            fileSystem: vfs,
            behaviorPath: PlayerBehaviorGraph.firstPersonBehaviorPath,
            skeletonPath: PlayerBehaviorGraph.firstPersonSkeletonPath,
            characterPath: PlayerBehaviorGraph.firstPersonCharacterPath
        )
        bridge.attachFirstPerson(graph: firstPersonGraph.instance)
        let body = try unwrap(
            builder.actorBuilder.playerRig.makePlayerBody(
                skeleton: graph.skeleton, pose: bridge.pose, equipped: equipped, appearance: nil
            ),
            what: "player body"
        )
        let arms = try unwrap(
            builder.actorBuilder.playerRig.makePlayerFirstPersonRig(
                skeleton: firstPersonGraph.skeleton,
                pose: bridge.firstPersonPose,
                equipped: equipped,
                appearance: nil
            ),
            what: "first-person arms"
        )
        return Assembled(
            graph: graph,
            body: body,
            bridge: bridge,
            builder: builder,
            arms: arms
        )
    }

    private static func unwrap<Value>(
        _ result: Result<Value, PlayerBodyError>,
        what: String
    ) throws -> Value {
        switch result {
        case let .success(value):
            value
        case let .failure(error):
            Issue.record("\(what) did not assemble: \(error.localizedDescription)")
            throw error
        }
    }

    /// Every skinned mesh's current bone palette, flattened, so two poses can be
    /// compared exactly.
    static func palettes(of body: PlayerBody) -> [float4x4] {
        palettes(of: body.assembly)
    }

    private static func palettes(of assembly: ActorAssembly<ActorRenderAsset>) -> [float4x4] {
        assembly.models
            .flatMap(\.asset.model.meshes)
            .filter(\.isSkinned)
            .flatMap(\.currentBoneMatrices)
    }

    /// Writes one report into gitignored `.logs/`. A rendered frame or a trace of
    /// the user's own install never enters the repository.
    static func write(_ report: String, to name: String) throws {
        let directory = try logsDirectory()
        try report.write(
            to: directory.appending(path: name), atomically: true, encoding: .utf8
        )
    }

    static func logsDirectory() throws -> URL {
        let directory = try RepositoryLogs.directory()
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true
        )
        return directory
    }
}
