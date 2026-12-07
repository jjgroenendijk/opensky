// Without game data, a marker plays no idle and reports why, and no kill move starts.

@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

@MainActor
struct IdleWithoutDataTests {
    @Test func aMarkerWithoutGameDataReportsTheMissingData() throws {
        let idles = IdleCoordinator(world: nil, data: nil)
        let record = try IdleMarker(record: ESMFixture.record("IDLM", formID: 0x10, fields: [
            ("EDID", ESMFixture.zstring("ChairMarker"))
        ]))
        let marker = IdleMarkerPlacement(
            reference: .plugin(name: "test.esm", objectID: 0x10),
            marker: ResolvedRecord(
                id: ResolvedFormID(plugin: "Test.esm", objectID: 0x10),
                record: record, sourcePlugin: "Test.esm"
            ),
            position: .zero
        )
        let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x20)
        let report = idles.select(at: marker, for: actor, now: 0)
        #expect(report.failure == "no game data")
        #expect(report.source == "ChairMarker")
        #expect(report.chosen == nil)
    }

    @Test func noKillMoveStartsWithoutGameData() {
        let idles = IdleCoordinator(world: nil, data: nil)
        let target = ReferenceKey.plugin(name: "test.esm", objectID: 0x20)
        #expect(!idles.startKillMove(
            "KillMoveStart",
            attacker: .player,
            target: target,
            kills: true
        ))
    }

    @Test func withoutGameDataTheSelectorPassesNoIdle() {
        let idles = IdleCoordinator(world: nil, data: nil)
        let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x20)
        let selector = IdleCoordinator.Selection.selector(
            idles, for: actor, target: nil, adjust: nil
        )
        #expect(selector.passing(roots: []).isEmpty)
    }
}
