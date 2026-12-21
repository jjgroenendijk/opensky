// The boss check of a location (docs/skyrim/quests/cleared-locations.md), over synthetic LCTN
// and DOBJ records.

import OpenSkyEngineTesting
import OpenSkyFormatsESM
@testable import OpenSkyGameData
import Testing

struct LocationClearingTests {
    private typealias Fixture = LocationStoreFixture
    private static let clearable = Fixture.clearable
    private static let barrow = Fixture.barrow

    private static func store(keywords: [UInt32]) throws -> LocationStore {
        try Fixture.store(keywords: keywords)
    }

    private static func key(_ id: UInt32) -> ReferenceKey {
        Fixture.key(id)
    }

    @Test func theLocationIsClearedWhenEveryCountedBossIsDead() throws {
        let store = try Self.store(keywords: [Self.clearable])
        #expect(store.locations(withBoss: Self.key(0x701)) == [Self.barrow])
        #expect(store.locations(withBoss: Self.key(0x702)).isEmpty)
        #expect(store.clearedState(of: Self.barrow) { _ in .dead } == true)
        let oneAlive = store.clearedState(of: Self.barrow) {
            $0 == Self.key(0x700) ? .dead : .alive
        }
        #expect(oneAlive == false)
    }

    /// A disabled boss is left out of the count; with no boss counted the state stays.
    @Test func aDisabledBossIsLeftOut() throws {
        let store = try Self.store(keywords: [Self.clearable])
        let oneDisabled = store.clearedState(of: Self.barrow) {
            $0 == Self.key(0x700) ? .disabled : .dead
        }
        #expect(oneDisabled == true)
        #expect(store.clearedState(of: Self.barrow) { _ in .disabled } == nil)
    }

    @Test func aDeathAgesOnlyForACheckWithAStamp() {
        func state(_ hour: Int?, _ stamp: Int?, cleared: Bool = false) -> LocationBossState {
            .afterDeath(at: hour, stamp: stamp, isCleared: cleared)
        }
        #expect(state(10, 250) == .dead)
        #expect(state(10, 251) == .alive)
        #expect(state(10, 730, cleared: true) == .dead)
        #expect(state(10, 731, cleared: true) == .alive)
        #expect(state(nil, 9999) == .dead)
        #expect(state(10, nil) == .dead)
    }

    @Test func aWorldMarkerNamesItsClearableLocation() throws {
        let store = try Fixture.store(keywords: [Self.clearable], worldMarker: 0x800)
        #expect(store.clearableLocationsByMarker() == [Self.key(0x800): Self.barrow])
        let plain = try Fixture.store(keywords: [], worldMarker: 0x800)
        #expect(plain.clearableLocationsByMarker().isEmpty)
    }

    @Test func theClearableKeywordMustBeOnTheLocationItself() throws {
        #expect(try Self.store(keywords: [Self.clearable]).isClearable(Self.barrow))
        #expect(try !Self.store(keywords: []).isClearable(Self.barrow))
    }
}
