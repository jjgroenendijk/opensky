import OpenSkyFormatsCore
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct ArchiveResourceIDTests {
    /// The worked example in docs/skyrim/formats/bsa.md#resource-ids.
    @Test func hashesThePageExample() {
        let id = ArchiveResourceID(path: "textures\\architecture\\farmhouse\\farmhouse01.dds")
        #expect(id == ArchiveResourceID(
            file: 0xDA38_8DCE, fileExtension: 0x0073_6464, folder: 0x12BE_284E
        ))
    }

    @Test func foldsCaseAndSlashes() {
        #expect(
            ArchiveResourceID(path: "Textures/Architecture/Farmhouse/FARMHOUSE01.DDS")
                == ArchiveResourceID(path: "textures\\architecture\\farmhouse\\farmhouse01.dds")
        )
    }

    @Test func hashesUpToTheLastDotAndKeepsFourExtensionBytes() {
        let id = ArchiveResourceID(path: "a\\b.c.dds5x")
        #expect(id.file == ArchiveResourceID(path: "a\\b.c.x").file)
        #expect(id.fileExtension == 0x3573_6464)
    }

    @Test func aNameWithoutADotHasNoFileHash() {
        let id = ArchiveResourceID(path: "textures\\readme")
        #expect(id.file == 0)
        #expect(id.fileExtension == 0)
        #expect(id.folder == ArchiveResourceID(path: "textures\\x.dds").folder)
    }

    @Test func aKnownFolderHashGivesTheSameID() {
        let folder = ArchiveResourceID.folderHash("Textures\\Architecture\\Farmhouse\\")
        #expect(
            ArchiveResourceID(folderHash: folder, name: "Farmhouse01.dds")
                == ArchiveResourceID(path: "textures\\architecture\\farmhouse\\farmhouse01.dds")
        )
    }

    @Test func aRootFileHasAFolderHashOfZero() {
        #expect(ArchiveResourceID(path: "x.dds").folder == 0)
    }
}
