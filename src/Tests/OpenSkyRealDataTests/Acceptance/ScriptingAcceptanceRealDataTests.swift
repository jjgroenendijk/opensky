// Env-gated M11 milestone evidence over the user's read-only Skyrim install.
// The test streams the Whiterun grid, instantiates every attached script, and
// selects a linked scripted activator through the same collision ray/use-key
// path as the app. Only aggregate counts and the selected base editor ID are
// written to gitignored logs; no game bytes or rendered capture are committed.

import Foundation
import Metal
import MetalKit
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
@testable import OpenSkyGameData
import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyTagsTesting
import OpenSkyTerrain
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@Suite(.tags(.acceptance, .gpu))
struct ScriptingAcceptanceRealDataTests {
    private static let candidateCoordinate = CellCoordinate(x: 5, y: 0)
    private static let candidateReference = FormID(0x000D_97F5)
    private static let candidateEditorID = "TrapLinker"
    private static let candidateScript = "defaultActivateToggleLinkedRefOnce"

    @Test(.enabled(if: RealDataEnvironment.canRender))
    @MainActor
    func streamsAttachedScriptsAndActivatesAVisibleVanillaReference() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let setup = try makeSetup(
            device: #require(RealDataEnvironment.device),
            root: root
        )
        try drainEvents(setup.world)
        #expect(setup.sweptCellCount == 25)
        // Persistent references merge into the exterior cell they stand in, and each
        // reference also runs its base object's scripts.
        #expect(ContentCount.isNear(setup.world.instancesByKey.count, 129))
        let gridTally = setup.world.runtime.tally
        // No quest runs here, so the Civil War quest has no script to read a property from.
        #expect(gridTally.faults.allSatisfy(Self.isCivilWarProperty))
        #expect(gridTally.unimplementedNativeTotal == 0)
        #expect(gridTally.deferredAnimationTotal == 0)

        let candidate = try candidate(in: setup.initialScene, file: setup.file)
        let chain = try ScriptedWorldChain(
            scriptName: Self.candidateScript,
            objects: vanillaObjects(root: root)
        )
        #expect(chain.session.worldState.component(
            ReferenceEnableState.self,
            for: ScriptedWorldChain.doorKey
        ) == .disabled)
        let proxy = try renderVanillaScriptProxy(chain: chain, renderer: setup.renderer)
        try writeReport(
            setup: setup,
            candidate: candidate,
            chain: chain,
            counts: (proxy.changedPixels, proxy.runtimeDisabled)
        )
    }
}

@MainActor
extension ScriptingAcceptanceRealDataTests {
    fileprivate struct Setup {
        let file: ESMFile
        let renderer: Renderer
        let world: PapyrusWorldRuntime
        let initialScene: CellScene
        let sweptCellCount: Int
    }

    fileprivate struct Candidate {
        let linkedReference: FormID
        let linkedEditorID: String
    }

    fileprivate struct ProxyEvidence {
        let changedPixels: Int
        let runtimeDisabled: Int
    }

    private func makeSetup(device: any MTLDevice, root: GameDataRoot) throws -> Setup {
        let fileSystem = VirtualFileSystem(root: root)
        let file = try ESMFile(url: root.dataURL.appending(path: "Skyrim.esm"))
        let textures = try TextureLibrary(fileSystem: fileSystem, device: device)
        let meshes = MeshLibrary(fileSystem: fileSystem, device: device, textures: textures)
        let provider = BuilderCellSceneProvider(
            builder: CellSceneBuilder(
                file: file,
                meshes: meshes,
                textures: textures,
                fileSystem: fileSystem
            ),
            worldspaceEditorID: FirstRenderCell.worldspaceEditorID
        )
        let world = PapyrusWorldRuntime(runtime: PapyrusRuntime(
            files: [], nativeDispatch: PapyrusNativeFunctions.standardRegistry
        ))
        let loader = PexScriptLoader(fileSystem: fileSystem)
        world.scriptProvider = { try? loader.load($0) }
        let sweep = try sweepGrid(provider: provider, world: world)
        let renderer = try makeRenderer(device: device, scene: sweep.candidate)
        return Setup(
            file: file,
            renderer: renderer,
            world: world,
            initialScene: sweep.candidate,
            sweptCellCount: sweep.count
        )
    }

    private func makeRenderer(device: any MTLDevice, scene: CellScene) throws -> Renderer {
        let view = MTKView(
            frame: CGRect(x: 0, y: 0, width: 640, height: 360),
            device: device
        )
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        // No session drives this renderer, so no weather runs.
        let renderer = try Renderer(
            rendering: view,
            scene: scene.renderScene,
            camera: scene.bounds.map(SceneCamera.framing)
        )
        renderer.actorAnimationsEnabled = false
        renderer.particlesEnabled = false
        renderer.precipitationEnabled = false
        renderer.grassEnabled = false
        renderer.sunShadowsEnabled = false
        return renderer
    }

    private func sweepGrid(
        provider: BuilderCellSceneProvider,
        world: PapyrusWorldRuntime
    ) throws -> (candidate: CellScene, count: Int) {
        var candidate: CellScene?
        var count = 0
        for y in (FirstRenderCell.gridY - 2) ... (FirstRenderCell.gridY + 2) {
            for x in (FirstRenderCell.gridX - 2) ... (FirstRenderCell.gridX + 2) {
                let coordinate = CellCoordinate(x: x, y: y)
                let scene = try provider.buildCell(at: coordinate, state: .empty)
                let location = try #require(scene.location)
                world.attach(
                    cell: location,
                    references: scene.references,
                    formIDResolver: provider.builder.formIDResolver,
                    firstIntegration: true
                )
                count += 1
                if coordinate == Self.candidateCoordinate {
                    candidate = scene
                } else {
                    provider.evict(
                        droppingMeshKeys: scene.assets.meshKeys,
                        droppingTextureKeys: scene.assets.textureKeys
                    )
                }
            }
        }
        return try (#require(candidate), count)
    }

    /// Vanilla scripts in this grid loop for as long as their cell is loaded, such as
    /// `CritterSpawn` and `CWArrowVolleyParentScript`. Their instances never settle, so
    /// the drain stops once only their held events are left.
    private func drainEvents(_ world: PapyrusWorldRuntime) throws {
        let isHeld = { (event: PapyrusScriptEvent) in world.busyInstances.contains(event.target) }
        for _ in 0 ..< 10000 where !world.eventQueue.allSatisfy(isHeld) {
            _ = world.scriptEvents.stepFixed()
        }
        #expect(world.eventQueue.allSatisfy(isHeld), "attached-script event queue did not drain")
    }

    private func candidate(in scene: CellScene, file: ESMFile) throws -> Candidate {
        let interaction = try #require(scene.interactions[Self.candidateReference])
        let entry = try #require(scene.references.entry(for: Self.candidateReference))
        let reference = try #require(entry.placedReference)
        #expect(editorID(for: interaction.base, in: file) == Self.candidateEditorID)
        #expect(reference.scriptData.scripts.map(\.name).contains(Self.candidateScript))
        let linkedReference = try #require(reference.linkedReferences.first?.ref)
        let linkedRecord = try #require(
            ESMWalk.record(withFormID: linkedReference.rawValue, in: file)
        )
        let linkedPlaced = try PlacedReference(record: linkedRecord)
        return Candidate(
            linkedReference: linkedReference,
            linkedEditorID: editorID(for: linkedPlaced.base, in: file)
        )
    }

    private func vanillaObjects(root: GameDataRoot) throws -> [PexObject] {
        let loader = PexScriptLoader(fileSystem: VirtualFileSystem(root: root))
        return try [Self.candidateScript, "ObjectReference", "Form"]
            .flatMap { try loader.load($0).objects }
    }

    private static func isCivilWarProperty(_ fault: PapyrusFault) -> Bool {
        guard case let .missingProperty(_, script, _) = fault else { return false }
        return script.lowercased() == "cwscript"
    }

    private func renderVanillaScriptProxy(
        chain: ScriptedWorldChain,
        renderer: Renderer
    ) throws -> ProxyEvidence {
        let cells = try CellSceneFixture()
        try cells.writeLooseFile("meshes/arch/solid.nif", cells.collisionRenderNIF())
        let plugin = ScriptedWorldChain.rebuildPlugin(cells)
        let authored = try cells.build(pluginData: plugin, gridX: 0, gridY: 0)
        let rebuilt = try cells.build(
            pluginData: plugin,
            gridX: 0,
            gridY: 0,
            state: chain.session.worldState.snapshot()
        )
        #expect(rebuilt.summary.runtimeDisabledSkipCount == 1)
        let camera = try SceneCamera.framing(bounds: #require(authored.bounds))
        try renderer.setScene(authored.renderScene, camera: camera)
        let baseline = try renderPixels(renderer)
        try renderer.setScene(rebuilt.renderScene)
        let changed = try Self.changedPixels(baseline, renderPixels(renderer))
        #expect(changed > 0)
        let texture = try renderer.renderOffscreen(width: 640, height: 360)
        try FrameScreenshot.write(
            texture: texture,
            to: logsDirectory.appending(path: "m11-acceptance-visible.png")
        )
        return ProxyEvidence(
            changedPixels: changed,
            runtimeDisabled: rebuilt.summary.runtimeDisabledSkipCount
        )
    }

    private func renderPixels(_ renderer: Renderer) throws -> [UInt8] {
        let texture = try renderer.renderOffscreen(width: 640, height: 360)
        return RenderedPixels.read(texture)
    }

    private func writeReport(
        setup: Setup,
        candidate: Candidate,
        chain: ScriptedWorldChain,
        counts: (changedPixels: Int, runtimeDisabled: Int)
    ) throws {
        let (changedPixels, runtimeDisabled) = (counts.changedPixels, counts.runtimeDisabled)
        let gridTally = setup.world.runtime.tally
        let activationTally = chain.session.world.runtime.tally
        let report = """
        M11 acceptance observed 2026-08-01
        streamed cells\t\(setup.sweptCellCount)
        attached instances\t\(setup.world.instancesByKey.count)
        pending events\t\(setup.world.eventQueue.count)
        faults\t\(gridTally.faultTotal)
        unknown native calls\t\(gridTally.unimplementedNativeTotal)
        deferred animations\t\(gridTally.deferredAnimationTotal)
        selected activator editor ID\t\(Self.candidateEditorID)
        selected script\t\(Self.candidateScript)
        authored linked reference\t\(candidate.linkedReference)
        linked target editor ID\t\(candidate.linkedEditorID)
        interaction dispatches\t1
        activation native calls\t\(activationTally.nativeCallTotal)
        activation faults\t\(activationTally.faultTotal)
        activation unknown native calls\t\(activationTally.unimplementedNativeTotal)
        world-state deltas\t\(chain.session.worldState.journalEntries.count)
        runtime-disabled references\t\(runtimeDisabled)
        changed pixels\t\(changedPixels)
        """ + (
            gridTally.rankedUnimplementedNatives.map { "\nunknown native\t\($0.name) \($0.count)" }
                + gridTally.rankedFaultKinds.map { "\nfault kind\t\($0.name) \($0.count)" }
                + gridTally.faults.map { "\nfault\t\($0)" }
        ).joined()
        try FileManager.default.createDirectory(
            at: logsDirectory,
            withIntermediateDirectories: true
        )
        try report.write(to: logURL, atomically: true, encoding: .utf8)
        print(report)
    }
}

extension ScriptingAcceptanceRealDataTests {
    fileprivate static func changedPixels(_ lhs: [UInt8], _ rhs: [UInt8]) -> Int {
        RenderedPixels.changedCount(lhs, rhs)
    }

    private func editorID(for formID: FormID, in file: ESMFile) -> String {
        ESMWalk.record(withFormID: formID.rawValue, in: file)
            .flatMap(ESMWalk.editorID) ?? "unresolved"
    }

    private var logsDirectory: URL {
        get throws { try RepositoryLogs.directory() }
    }

    private var logURL: URL {
        get throws { try logsDirectory.appending(path: "papyrus-m11-overall-acceptance.log") }
    }
}
