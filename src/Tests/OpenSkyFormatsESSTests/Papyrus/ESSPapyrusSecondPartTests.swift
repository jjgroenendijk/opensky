// The lists that end the Papyrus table: each layout reads to the table's last byte, and a
// list without a known layout is named.

import Foundation
@testable import OpenSkyFormatsESS
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct ESSPapyrusSecondPartTests {
    private static func status(_ lists: [Int: [Data]]) throws -> ESSDecodeStatus {
        var fixture = ESSPapyrusFixture()
        fixture.secondPart = lists
        return try ESSPapyrus(data: fixture.build()).stackStatus
    }

    /// `head` bytes of zero, then each count with its zeroed elements.
    private static func element(
        head: Int, _ lists: [(count: UInt8, size: Int)], tail: Int = 0
    ) -> Data {
        lists.reduce(Data(count: head)) { data, list in
            data + Data([list.count, 0, 0, 0]) + Data(count: Int(list.count) * list.size)
        } + Data(count: tail)
    }

    @Test(arguments: [
        (0, 8), (1, 8), (2, 8), (3, 16), (4, 16), (7, 17), (9, 9), (10, 15), (11, 7), (12, 7),
        (14, 4), (16, 8)
    ])
    func fixedSizeListIsSkipped(list: Int, size: Int) throws {
        let elements = [Data(repeating: 0xFF, count: size), Data(repeating: 0xFF, count: size)]
        #expect(try Self.status([list: elements]) == .complete)
    }

    @Test(arguments: [(0, 28 + 1), (3, 1), (6, 12), (2, 0)])
    func kindDecidesTheFields(kind: UInt8, extra: Int) throws {
        #expect(try Self.status([8: [Data([kind]) + Data(count: 7 + extra)]]) == .complete)
    }

    @Test func listsOfListsAreSkipped() throws {
        let twoReferenceLists = Data(count: 7) + Data([2, 0, 0, 0, 1, 0, 0, 0]) + Data(count: 9)
        let event = Self.element(head: 3, [(1, 0), (5, 1), (1, 0), (1, 4), (2, 7)])
        let nested = Self.element(head: 3, [(1, 4), (2, 4), (3, 5)], tail: 4)
        let status = try Self.status([
            5: [Self.element(head: 0, [(4, 1)])],
            13: [twoReferenceLists],
            15: [event, event],
            17: [Self.element(head: 3, [(2, 9)])],
            18: [nested],
            19: [Self.element(head: 3, [(1, 5)], tail: 4)],
            20: [Self.element(head: 4, [(3, 4)])]
        ])
        #expect(status == .complete)
    }

    @Test func listWithoutALayoutIsNamed() throws {
        let status = try Self.status([6: [Data(count: 4)]])
        #expect(status.blockedBy?.contains("list 4a") == true)
    }

    @Test func bytesAfterTheLastListAreReported() throws {
        var fixture = ESSPapyrusFixture()
        let papyrus = try ESSPapyrus(data: fixture.build() + Data([0]))
        #expect(!papyrus.stackStatus.isComplete)
    }
}
