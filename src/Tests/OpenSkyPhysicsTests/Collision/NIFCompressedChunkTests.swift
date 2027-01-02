// Welding values and references of compressed mesh chunks.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import simd
import Testing

/// docs/skyrim/formats/nif-collision.md#welding
struct NIFCompressedChunkTests {
    private static func soups(
        welding: [UInt16] = Array(repeating: 0, count: 7), type: UInt8 = 0,
        reference: UInt16? = nil
    ) throws -> [NIFCompressedCollisionMesh.Soup] {
        try NIFCompressedCollisionMesh.decode(
            data: NIFCollisionFixture.compressedData(
                materials: [7, 8], chunkWelding: welding, weldingType: type,
                secondChunkReference: reference
            ),
            shapeScale: SIMD3(repeating: 1)
        )
    }

    private static func packed(_ first: UInt16, _ second: UInt16, _ third: UInt16) -> UInt16 {
        first | second << 5 | third << 10
    }

    /// One strip of 4 and one plain triangle: the strip uses places 0 and 1, the plain one 4.
    @Test func eachTriangleTakesTheValueAtItsFirstIndex() throws {
        let value = Self.packed(1, 2, 3)
        let chunk = try Self.soups(welding: [value, value, 9, 9, value, 9, 9])[1]
        #expect(chunk.indices == [0, 1, 2, 1, 3, 2, 0, 2, 3])
        #expect(chunk.welding.map(\.rawValue) == [value, Self.packed(3, 1, 2), value])
    }

    @Test func aNumberIsAnAngleOfTwelveDegreesEach() throws {
        let welding = NIFTriangleWelding(rawValue: Self.packed(15, 31, 20))
        #expect(welding.angle(ofEdge: 0) == 0)
        #expect(welding.angle(ofEdge: 1) == nil)
        #expect(try abs(#require(welding.angle(ofEdge: 2)) - .pi / 3) < 1e-5)
    }

    @Test func onlyTheTypeOfTheGameIsUsed() throws {
        #expect(try Self.soups(type: 6).allSatisfy { $0.welding.isEmpty })
    }

    @Test func aChunkWithAReferenceCopiesTheOtherChunk() throws {
        let soups = try Self.soups(reference: 0)
        #expect(soups.count == 3)
        #expect(soups[2].vertices == soups[1].vertices)
        #expect(soups[2].indices == soups[1].indices)
        #expect(soups[2].material == soups[1].material)
    }

    @Test func aReferenceInTheOtherChunkIsNotFollowed() throws {
        #expect(try Self.soups(reference: 1)[2].indices.isEmpty)
    }

    @Test func aReferencePastTheListFails() {
        #expect(throws: NIFError.self) { try Self.soups(reference: 5) }
    }
}
