// The collision of an arrow model is read and cached apart from the whole model.

import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
@testable import OpenSkyPhysics
import Testing

struct NIFCollisionLibraryTests {
    private static let arrow = NIFFixture.file(blocks: [
        .init("NiNode", NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(collisionRef: 1))),
        .init("bhkCollisionObject", NIFCollisionFixture.collisionObject(body: 2)),
        .init("bhkRigidBody", NIFCollisionFixture.rigidBody(shape: 3)),
        .init("bhkBoxShape", NIFCollisionFixture.box(SIMD3(repeating: 0.3)))
    ])

    @Test func anArrowModelIsKeptForEachLook() throws {
        let library = NIFCollisionLibrary(fileSystem: InMemoryFileSource(files: [
            "meshes\\arrow.nif": Self.arrow, "meshes\\broken.nif": Self.arrow.prefix(20)
        ]))
        let landed = try library.model(path: "arrow.nif", ammunition: .landed)
        #expect(landed.bodies.count == 1)
        let again = try library.model(path: "arrow.nif", ammunition: .landed)
        #expect(again.bodies.count == 1)
        let keys = [AmmunitionLook.landed, .pile(1)].map {
            library.canonicalKey(for: "arrow.nif", ammunition: $0)
        }
        #expect(Set(keys).count == 2)
        #expect(keys.map(NIFCollisionLibrary.fileKey) == [
            "meshes\\arrow.nif", "meshes\\arrow.nif"
        ])
        #expect(throws: NIFCollisionLibraryError.self) {
            try library.model(path: "missing.nif", ammunition: .landed)
        }
        #expect(throws: NIFCollisionLibraryError.self) {
            try library.model(path: "broken.nif", ammunition: .landed)
        }
    }
}
