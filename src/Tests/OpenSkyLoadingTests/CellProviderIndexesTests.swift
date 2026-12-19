import Foundation
import Metal
@testable import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyLoading
@testable import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyTagsTesting
import OpenSkyWorldInterface
import Synchronization
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct CellProviderIndexesTests {
    @Test
    func buildsCompleteProviderFromSyntheticPlugin() async throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let installURL = FileManager.default.temporaryDirectory.appending(
            path: "CellProviderIndexesTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        let dataURL = installURL.appending(path: "Data", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dataURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: installURL) }
        try ESMFixture.tes4().write(to: dataURL.appending(path: "Skyrim.esm"))

        let root = GameDataRoot(
            installURL: installURL,
            dataURL: dataURL,
            source: .environment
        )
        let fileSystem = VirtualFileSystem(dataURL: dataURL, archiveURLs: [])
        let events = Mutex<[WorldLoadEvent]>([])
        let session = try await CellProviderIndexes.loadSession(
            root: root,
            fileSystem: fileSystem,
            device: device,
            localizationLanguage: "french",
            terrainLODConfigurationStore: .fallback(),
            progress: WorldLoadProgress { event in events.withLock { $0.append(event) } }
        )
        let provider = session.data
        var timeline = WorldLoadTimeline()
        for event in events.withLock(\.self) {
            timeline.apply(event)
        }
        // The app opens the archives and the asset cache and starts the session itself, so
        // only those stages stay pending.
        let appStages: [WorldLoadStage] = [.archives, .assetCache, .renderer, .gameSystems]
        #expect(timeline.finishedCount == WorldLoadStage.allCases.count - appStages.count)
        #expect(appStages.allSatisfy { timeline.state(of: $0) == .pending })
        #expect(timeline.state(of: .worldSession) != .pending)

        #expect(provider.scriptFileSystem as? VirtualFileSystem === fileSystem)
        #expect(provider.scriptFormIDResolver.pluginName == "Skyrim.esm")
        #expect(provider.weatherSystem == nil)
        #expect(provider.soundStore != nil)
        #expect(provider.aspcStore != nil)
        #expect(provider.musicStore != nil)
        #expect(provider.globalStore != nil)
        #expect(provider.dialogueStore != nil)
        #expect(provider.persistentReferences != nil)
        #expect(provider.inventoryBaselines != nil)
        #expect(provider.rules.equipmentCatalog != nil)
        #expect(provider.movementConfiguration.walkSpeed.value == 100)
        #expect(provider.movementConfiguration.runSpeed.value == 370)
    }

    @Test
    func cancelledLoadThrowsBeforeTheFirstStage() async throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let root = GameDataRoot(
            installURL: URL(filePath: "/nonexistent"),
            dataURL: URL(filePath: "/nonexistent/Data"),
            source: .environment
        )
        let task = Task {
            unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
            _ = try await CellProviderIndexes.loadSession(
                root: root,
                fileSystem: VirtualFileSystem(dataURL: root.dataURL, archiveURLs: []),
                device: device,
                terrainLODConfigurationStore: .fallback()
            )
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
