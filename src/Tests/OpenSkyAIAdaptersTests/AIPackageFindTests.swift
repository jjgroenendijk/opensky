// What a Find procedure takes from the loaded cells (docs/skyrim/ai/find-procedure.md).

import Foundation
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIPackageFindTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let apple: UInt32 = 0x30

    init() throws {
        host.fakeStreamer.residents.residentReferenceIndexResult = try RuntimeReferenceIndex(
            entries: [
                PackageRuntimeFixture.residentActor(0x500, base: 0x600),
                PackageRuntimeFixture.residentActor(0x501, base: 0x601),
                Self.placed(0x502, base: Self.apple, x: 300),
                Self.placed(0x503, base: Self.apple, x: 100),
                Self.placed(0x504, base: Self.apple, x: 900)
            ]
        )
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(position: .zero)
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    private static func placed(
        _ id: UInt32, base: UInt32, x: Float
    ) throws -> RuntimeReferenceEntry {
        var data = Data()
        for value in [x, 0, 0, 0, 0, 0] {
            data.appendFloat32(value)
        }
        let fields = ESMFixture.field("NAME", FormListFixture.uint32(base)) + ESMFixture.field(
            "DATA",
            data
        )
        let record = try ESMFixture.parseRecord(ESMFixture.record("REFR", formID: id, data: fields))
        return try RuntimeReferenceEntry(
            key: PackageRuntimeFixture.key(id), formID: FormID(id), isPersistent: false,
            record: .reference(PlacedReference(record: record))
        )
    }

    private func find(_ kind: Int32, _ value: UInt32, radius: Float) -> [ReferenceKey] {
        let target = Package.Target(rawKind: kind, value: value, countOrDistance: 0)
        let result = adapter.worlds.packageAction(
            .find(target, center: .zero, radius: radius), actor: Self.actor
        )
        guard case let .found(finds) = result else { return [] }
        return finds.map(\.reference)
    }

    @Test func theNearestObjectInTheRadiusComesFirst() {
        #expect(find(1, Self.apple, radius: 500)
            == [PackageRuntimeFixture.key(0x503), PackageRuntimeFixture.key(0x502)])
        #expect(find(1, Self.apple, radius: .infinity).count == 3)
    }

    /// Type 25 is an actor, but never the one that looks. Type 18 is nothing.
    @Test func anObjectTypeIsMatchedByItsNumber() {
        #expect(find(2, 25, radius: 500) == [PackageRuntimeFixture.key(0x501)])
        #expect(find(2, 0, radius: 200).count == 2)
        for type: UInt32 in [1, 15, 18, 19, 20, 26, 27, 99] {
            #expect(find(2, type, radius: 500).isEmpty)
        }
    }

    @Test func aSelectorOfTheActorItselfGivesTheActor() {
        #expect(find(6, 0, radius: 1) == [Self.actor])
    }

    /// What belongs to someone else comes after what the actor may take.
    @Test func ownedThingsAreStillFound() {
        host.fakeCrime.crimeOwnerResult = .actor(PackageRuntimeFixture.key(0x700))
        host.fakeCrime.crimeActorResult = CrimeActor()
        #expect(find(1, Self.apple, radius: 500).count == 2)
    }
}
