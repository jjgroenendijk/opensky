// The nodes and trailing bones of a skeleton mesh are read once per skeleton.

import Foundation
@testable import OpenSkyCells
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
import Testing

struct CellSceneCachesSkeletonTests {
    private static func node(_ name: UInt32, controller: Int32, children: [Int32]) -> Data {
        NIFFixture.niNode(
            prefix: NIFFixture.avObjectPrefix(
                nameIndex: name, extraDataRefs: [], controllerRef: controller, translation: .zero
            ),
            children: children
        )
    }

    @Test func aSkeletonMeshIsReadOnce() {
        let path = "meshes\\skeleton.nif"
        var files = InMemoryFileSource(files: [path: NIFFixture.file(blocks: [
            .init("NiNode", Self.node(0, controller: -1, children: [1])),
            .init("NiNode", Self.node(1, controller: 2, children: [])),
            .init("BSLagBoneController", NIFBlockFixture.lagBoneController(
                linearVelocity: 4, linearRotation: 4, maximumDistance: 30
            ))
        ], strings: ["Root", "Tail"])])
        let caches = CellSceneCaches()
        #expect(caches.skeletonModel(meshPath: path, rigBones: ["Root"], in: files)
            .lagBones != nil)
        files[path] = nil
        #expect(
            caches.skeletonModel(meshPath: path, rigBones: ["Root"], in: files)
                .lagBones != nil,
            "the kept answer"
        )
        #expect(caches.skeletonModel(meshPath: "meshes\\none.nif", rigBones: [], in: files)
            .lagBones == nil)
    }
}
