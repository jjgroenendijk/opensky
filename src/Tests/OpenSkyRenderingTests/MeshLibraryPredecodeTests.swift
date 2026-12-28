// Parallel decode ahead of a build's loads: the loads must take the decodes and
// give the same result. Synthetic NIFs only (AGENTS.md Legal).

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import Testing

extension MeshLibraryTests {
    @Test(.enabled(if: Self.hasDevice)) func predecodeServesTheLoadsOfABuild() throws {
        let device = try #require(Self.device)
        let paths = (0 ..< 5).map { "meshes\\clutter\\cup\($0).nif" }
        for index in 0 ..< 5 {
            try writeLooseFile("meshes/clutter/cup\(index).nif", staticNIF())
        }
        try writeLooseFile("meshes/clutter/broken.nif", Data([1, 2, 3]))
        let library = try library(device: device)
        library.predecode(paths: paths + ["meshes\\clutter\\broken.nif"])
        #expect(library.predecoded.count == 6)
        for path in paths {
            _ = try library.model(path: path)
        }
        #expect(throws: MeshLibraryError.self) {
            _ = try library.model(path: "meshes\\clutter\\broken.nif")
        }
        #expect(library.predecoded.isEmpty)
        #expect(library.loadedCount == 5)
        library.predecode(paths: paths)
        #expect(library.predecoded.isEmpty)
    }

    /// A model prepared elsewhere serves the next load, and never replaces a loaded one.
    @Test(.enabled(if: Self.hasDevice)) func aPreparedModelServesTheNextLoad() throws {
        let device = try #require(Self.device)
        try writeLooseFile("meshes/clutter/cup.nif", staticNIF())
        let library = try library(device: device)
        let prepared = try PreparedModel(
            path: "clutter\\cup.nif", fileSystem: library.fileSystem, device: device
        )
        #expect(!library.isLoaded(path: "clutter\\cup.nif"))
        library.adopt(prepared)
        #expect(library.isLoaded(path: "clutter\\cup.nif"))
        let model = try library.model(path: "meshes\\clutter\\cup.nif")
        #expect(model === prepared.model)
        #expect(library.loadedCount == 0)
        #expect(library.modelBounds.count == 1)
        try library.adopt(PreparedModel(
            path: "clutter\\cup.nif", fileSystem: library.fileSystem, device: device
        ))
        #expect(try library.model(path: "clutter\\cup.nif") === model)
        #expect(throws: MeshLibraryError.self) {
            _ = try PreparedModel(
                path: "clutter\\none.nif", fileSystem: library.fileSystem, device: device
            )
        }
    }

    @Test(.enabled(if: Self.hasDevice)) func preparseFeedsActorLoadsOnce() throws {
        let device = try #require(Self.device)
        let paths = (0 ..< 4).map { "meshes\\armor\\part\($0).nif" }
        for index in 0 ..< 4 {
            try writeLooseFile("meshes/armor/part\(index).nif", staticNIF())
        }
        let library = try library(device: device)
        library.preparse(paths: paths)
        #expect(library.preparsed.count == 4)
        for path in paths {
            _ = try library.loadActorModel(path: path, skeleton: nil).get()
        }
        library.dropPreparsed()
        library.preparse(paths: paths)
        #expect(library.preparsed.isEmpty)
        library.decodesInParallel = false
        library.evict(dropping: Set(library.drainTouchedKeys()))
        library.preparse(paths: paths)
        #expect(library.preparsed.isEmpty)
    }
}
