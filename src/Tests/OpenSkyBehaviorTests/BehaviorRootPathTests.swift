// The root behaviour of a project: the project names a character file, and that file names
// the behaviour. Synthetic streams from HKTagfileFixture.

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
import Testing

struct BehaviorRootPathTests {
    private static let folder = "meshes\\actors\\canine\\"
    private static let project = folder + "wolfproject.hkx"
    private static let character = folder + "characters wolf\\wolfcharacter.hkx"

    /// A `className` object with one string member, reached through `m_stringData`.
    private static func file(
        _ className: String, strings: String, member: HKTagfileFixture.Member,
        write: (inout HKTagfileFixture) -> Void
    ) -> Data {
        var fixture = HKTagfileFixture()
        fixture.fileInfo(version: 3)
        fixture.classDefinition(strings, members: [member])
        fixture.classDefinition(className, members: [.init("stringData", 8, strings)])
        fixture.object(classIndex: 2)
        fixture.bytes([0x01])
        fixture.int(2)
        fixture.object(classIndex: 1)
        fixture.bytes([0x01])
        write(&fixture)
        fixture.end()
        return fixture.data
    }

    private static let projectFile = file(
        "hkbProjectData", strings: "hkbProjectStringData",
        member: .init("characterFilenames", 0x1A)
    ) {
        $0.int(1)
        $0.string("Characters Wolf\\WolfCharacter.hkx")
    }

    @Test func theCharacterFileNamesTheRootBehavior() throws {
        let files = InMemoryFileSource(files: [
            Self.project: Self.projectFile,
            Self.character: Self.file(
                "hkbCharacterData", strings: "hkbCharacterStringData",
                member: .init("behaviorFilename", 10)
            ) { $0.string("Behaviors Wolf\\WolfBehavior.hkx") }
        ])
        #expect(try BehaviorProjectAsset.rootBehaviorPath(
            fileSystem: files, projectPath: Self.project
        ) == Self.folder + "behaviors wolf\\wolfbehavior.hkx")
    }

    @Test func aCharacterWithoutABehaviorHasNoRoot() {
        let files = InMemoryFileSource(files: [
            Self.project: Self.projectFile,
            Self.character: Self.file(
                "hkbCharacterData", strings: "hkbCharacterStringData",
                member: .init("rigName", 10)
            ) { $0.string("skeleton.hkx") }
        ])
        #expect(throws: BehaviorProjectAssetError.noCharacter(Self.character)) {
            try BehaviorProjectAsset.rootBehaviorPath(
                fileSystem: files, projectPath: Self.project
            )
        }
    }
}
