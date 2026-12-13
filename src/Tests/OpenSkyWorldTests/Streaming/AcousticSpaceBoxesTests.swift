// Placed acoustic space boxes found in a cell's references, and kept per cell build.

import Foundation
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyRendering
@testable import OpenSkyWorld
import OpenSkyWorldState
import Testing

@MainActor
struct AcousticSpaceBoxesTests {
    @Test func aReferenceOfAnAcousticSpaceWithABoxIsFound() throws {
        let references = try Self.references([(0x200, base: 0x500), (0x201, base: 0x600)])
        let boxes = AcousticSpaceBoxes.find(in: references) { $0 == 0x500 }
        #expect(boxes.map(\.reference) == [FormID(0x200)])
        #expect(boxes.first?.space == FormID(0x500))
    }

    @Test func aCellIsSearchedOncePerBuild() throws {
        let references = try Self.references([(0x200, base: 0x500)])
        var store = AcousticSpaceBoxes()
        var asked = 0
        let isSpace: (UInt32) -> Bool = { base in
            asked += 1
            return base == 0x500
        }
        let scene = Self.scene(references, sequence: 1)
        #expect(store.boxes(of: scene, isSpace: isSpace).count == 1)
        #expect(store.boxes(of: scene, isSpace: isSpace).count == 1)
        #expect(asked == 1)
        #expect(store.boxes(of: Self.scene(references, sequence: 2), isSpace: isSpace).count == 1)
        #expect(asked == 2)
        store.keep([])
        #expect(store.boxes(of: scene, isSpace: isSpace).count == 1)
        #expect(asked == 3)
        #expect(store.boxes(of: Self.scene(references, sequence: 1, located: false)) { _ in true }
            .isEmpty)
    }

    private static func scene(
        _ references: RuntimeReferenceIndex, sequence: UInt64, located: Bool = true
    ) -> CellScene {
        CellScene(
            renderScene: RenderScene(instances: []),
            summary: CellLoadSummary(
                cellName: "space", gridX: 0, gridY: 0,
                totalRefCount: 0, drawnRefCount: 0,
                unsupportedBaseSkipCount: 0, markerSkipCount: 0,
                modelFailureSkipCount: 0, malformedRefSkipCount: 0,
                modelCount: 0, textureCount: 0, missingTextureCount: 0
            ),
            bounds: nil,
            location: located ? .interior(FormID(0x10)) : nil,
            references: references,
            stateSequence: sequence
        )
    }

    /// REFRs with an `XPRM` box of half extents 64, at the origin.
    private static func references(
        _ placed: [(UInt32, base: UInt32)]
    ) throws -> RuntimeReferenceIndex {
        var entries: [RuntimeReferenceEntry] = []
        for (formID, base) in placed {
            var name = Data()
            name.appendUInt32(base)
            var xprm = Data()
            for value: Float in [64, 64, 64, 1, 0, 0, 0.15] {
                xprm.appendFloat32(value)
            }
            xprm.appendUInt32(PlacedReference.PrimitiveType.box.rawValue)
            let bytes = ESMFixture.record(
                "REFR", formID: formID,
                data: ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
                    + ESMFixture.field("XPRM", xprm)
            )
            let children = try ESMGroup.parseChildren(in: bytes, range: 0 ..< bytes.count)
            guard case let .record(record)? = children.first else {
                throw ESMError.malformed("fixture did not produce a record")
            }
            try entries.append(RuntimeReferenceEntry(
                key: .plugin(name: "space.esm", objectID: formID),
                formID: FormID(formID),
                isPersistent: false,
                record: .reference(PlacedReference(record: record))
            ))
        }
        return RuntimeReferenceIndex(entries: entries)
    }
}
