// Two interiors joined by one load door pair, for the quest marker routes.

public import Foundation
@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
public import OpenSkyWorldInterface

extension CellSceneBuilderFixture {
    /// House `0x1000` holds door `0x210` at x 100; cave `0x2000` holds its partner
    /// `0x211` and a static `0x212` at x 500. Both doors use DOOR `0x100`.
    /// `lock` is the house door's `XLOC` payload.
    public func doorPairPlugin(
        minimalUse: Bool = false, lock: Data? = nil, houseDoorFields: Data = Data()
    ) -> Data {
        let flags: UInt8 = minimalUse ? 0x08 : 0
        let door = ESMFixture.record(
            "DOOR", formID: 0x100, data: ESMFixture.field("FNAM", Data([flags]))
        )
        let house = interiorCellGroup(formID: 0x1000, refs: refrRecord(
            formID: 0x210, base: 0x100, position: [100, 0, 0],
            teleport: TeleportFixture(door: 0x211, position: .zero, rotation: .zero),
            extraFields: (lock.map { ESMFixture.field("XLOC", $0) } ?? Data()) + houseDoorFields
        ))
        let cave = interiorCellGroup(formID: 0x2000, refs: refrRecord(
            formID: 0x211, base: 0x100,
            teleport: TeleportFixture(door: 0x210, position: [100, 0, 0], rotation: .zero)
        ) + refrRecord(formID: 0x212, base: 0x101, position: [500, 0, 0]))
        return ESMFixture.tes4(masters: [])
            + ESMFixture.topGroup("DOOR", contents: door)
            + ESMFixture.topGroup(
                "STAT", contents: ESMFixture.record("STAT", formID: 0x101, data: Data())
            )
            + ESMFixture.topGroup("CELL", contents: house + cave)
    }
}

extension CellSceneFixture {
    /// The records of interior `0x1000`, where door `0x210` leads to door `0x211` at `farPoint`.
    public static func linkedDoors(farPoint: SIMD3<Float>) throws -> PlacedRecordLookup {
        let fixtures = try CellSceneFixture()
        let doors = fixtures.refrRecord(
            formID: 0x210, base: 0x100,
            teleport: TeleportFixture(door: 0x211, position: farPoint, rotation: .zero)
        ) + fixtures.refrRecord(
            formID: 0x211, base: 0x100, position: farPoint,
            teleport: TeleportFixture(door: 0x210, position: .zero, rotation: .zero)
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup(
                "CELL", contents: fixtures.interiorCellGroup(formID: 0x1000, refs: doors)
            )
        )
        return PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", file)]))
    }
}
