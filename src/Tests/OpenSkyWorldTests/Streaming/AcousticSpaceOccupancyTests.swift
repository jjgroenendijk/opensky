// Which placed acoustic space box is current as the player moves through boxes.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
@testable import OpenSkyWorld
import Testing

@MainActor
struct AcousticSpaceOccupancyTests {
    private func box(_ objectID: UInt32, space: UInt32) throws -> AcousticSpaceBox {
        let volume = try #require(TriggerVolume.placed(
            reference: .plugin(name: "space.esm", objectID: objectID),
            formID: FormID(objectID),
            transform: MatrixMath.translation(.zero),
            geometry: .box(halfExtents: SIMD3(repeating: 64))
        ))
        return AcousticSpaceBox(reference: FormID(objectID), space: FormID(space), volume: volume)
    }

    @Test func theBoxEnteredLastWinsAnOverlap() throws {
        let hall = try box(1, space: 0x10)
        let alcove = try box(2, space: 0x20)
        var occupancy = AcousticSpaceOccupancy()
        occupancy.update(holding: [hall])
        #expect(occupancy.current?.space == FormID(0x10))
        occupancy.update(holding: [hall, alcove])
        #expect(occupancy.current?.space == FormID(0x20))
    }

    @Test func leavingAnotherBoxKeepsTheCurrentOne() throws {
        let hall = try box(1, space: 0x10)
        let alcove = try box(2, space: 0x20)
        var occupancy = AcousticSpaceOccupancy()
        occupancy.update(holding: [alcove])
        occupancy.update(holding: [hall, alcove])
        occupancy.update(holding: [hall])
        #expect(occupancy.current?.space == FormID(0x10))
    }

    @Test func leavingTheCurrentBoxLeavesNoneCurrentEvenInsideAnother() throws {
        let hall = try box(1, space: 0x10)
        let alcove = try box(2, space: 0x20)
        var occupancy = AcousticSpaceOccupancy()
        occupancy.update(holding: [hall])
        occupancy.update(holding: [hall, alcove])
        occupancy.update(holding: [hall])
        #expect(occupancy.current == nil)
        occupancy.update(holding: [])
        #expect(occupancy.current == nil)
    }
}
