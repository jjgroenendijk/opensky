// The race DATA head and hair biped objects and flags 2, from a synthetic DATA block.
// No game assets.

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct RacePropertiesSlotsTests {
    /// The head and hair biped objects and the flags 2 word, at bytes 68, 72, and 124.
    @Test func aRaceNamesItsHeadAndHairSlotsAndFlagsTwo() throws {
        var bytes = Data(count: 164)
        // Each value fits its low byte; the other three little-endian bytes stay 0.
        bytes[68] = 1
        bytes[72] = 2
        bytes[124] = 0x12
        var reader = BinaryReader(bytes)
        let properties = try RaceProperties(&reader)
        #expect(properties.headSlots == BodySlots(rawValue: 1 << 1))
        #expect(properties.hairSlots == BodySlots(rawValue: 1 << 2))
        #expect(properties.behaviourFlags == [.fleesInsteadOfFighting, .riddenMountMayFight])
        #expect(!properties.behaviourFlags.contains(.velocityObstacleAvoidance))
        #expect(!properties.behaviourFlags.contains(.riddenMountSkipsAI))
    }
}
