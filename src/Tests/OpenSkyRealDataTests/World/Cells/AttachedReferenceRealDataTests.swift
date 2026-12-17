// The rotating bridges of Fahlbtharz hang from a rotate helper whose model is only an
// editor marker. The helper still runs its graph, so its attach node can turn.

@testable import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyObjectAnimation
import OpenSkyTagsTesting
import OpenSkyWorldInterface
import Testing

@Suite(.tags(.gpu))
struct AttachedReferenceRealDataTests {
    /// `DLC2Fahlbtharz01`, a rotate helper in it, and a bridge that hangs from it, as Dragonborn
    /// object IDs; the load order gives the top byte.
    private static let cell: UInt32 = 0x0142FA
    private static let helper: UInt32 = 0x01DD74
    private static let bridge: UInt32 = 0x01DD72

    @Test(.enabled(if: RealDataEnvironment.canRender))
    func aMarkerHelperRunsAGraphForItsAttachedBridges() throws {
        let install = try RealDataInstall.load()
        let root = try #require(RealDataEnvironment.dataRoot)
        let plugins = ActivePluginFiles.load(root: root, baseFile: install.file)
        let index = try #require(plugins.firstIndex { $0.name == "Dragonborn.esm" })
        let plugin = UInt32(index) << 24
        let helper = plugin | Self.helper
        let builder = CellSceneBuilder(
            file: install.file, meshes: install.meshes, textures: install.textures,
            fileSystem: install.fileSystem, plugins: plugins
        )
        let scene = try builder.interiorBuilder
            .buildInteriorScene(cellFormID: FormID(plugin | Self.cell))
        let bridge = scene.attachedReferences.first { $0.child == plugin | Self.bridge }
        #expect(bridge?.parent == helper)
        #expect(scene.animatedObjects.contains { $0.reference == helper })
    }
}
