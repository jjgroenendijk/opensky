// The head parts after a race change: own parts, the race's alone, or both.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

struct RaceChangeHeadPartsTests {
    private func race(flags: UInt32) throws -> Race {
        var data = Data(count: 0x20)
        data.appendUInt32(flags)
        data.append(Data(count: 128 - data.count))
        return try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0xCDD84, data: ESMFixture.field("DATA", data)
            )),
            localized: false
        )
    }

    private let own = [FormID(0x10), FormID(0x11)]

    @Test func aRaceWithNeitherFlagKeepsTheActorsOwnParts() throws {
        #expect(try RaceChangeHeadParts.parts(own: own, race: race(flags: 0), isFemale: false)
            == nil)
    }

    @Test func anOverrideRaceShowsOnlyItsOwnParts() throws {
        #expect(try RaceChangeHeadParts.parts(
            own: own, race: race(flags: 0x0800_0000), isFemale: false
        )?.isEmpty == true)
    }

    @Test func anOverlayRaceAddsTheActorsPartsOnTop() throws {
        #expect(try RaceChangeHeadParts.parts(
            own: own, race: race(flags: 0x0400_0000), isFemale: true
        ) == own)
    }
}
