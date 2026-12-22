// Sync points: the shared set and the phase mapping between two clips.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorSyncPointsTests {
    /// A walk of 1 s with feet at 0.2 and 0.7, a run of 0.8 s with feet at 0.1 and 0.3.
    @Test func aFollowerMatchesTheLeadersPlaceBetweenSharedPoints() throws {
        let walk = BehaviorClipSyncPoints(points: [(1, 0.7), (0, 0.2)], length: 1)
        let run = BehaviorClipSyncPoints(points: [(0, 0.1), (1, 0.3), (2, 0.5)], length: 0.8)
        let ids = BehaviorClipSyncPoints.shared([walk, run])
        #expect(ids == [1, 0], "the first clip's own order")
        // 0.45 is half-way from 0.2 to 0.7, so the run is half-way from 0.1 to 0.3.
        let anchor = try #require(walk.anchor(at: 0.45, ids: ids))
        #expect(anchor.segment == 1)
        #expect(try abs(#require(run.time(at: anchor)) - 0.2) < 0.0001)
        // 0.95 is half-way along the wrapping segment 0.7 to 1.2; the run's runs 0.3 to 0.9.
        let wrapping = try #require(walk.anchor(at: 0.95, ids: ids))
        #expect(wrapping.segment == 0)
        #expect(try abs(#require(run.time(at: wrapping)) - 0.6) < 0.0001)
        // Before the first point the time wraps into the last segment.
        #expect(walk.anchor(at: 0.1, ids: ids)?.segment == 0)
    }

    @Test func aClipWithoutTheSharedPointsHasNoAnchoredTime() {
        let walk = BehaviorClipSyncPoints(points: [(0, 0.2)], length: 1)
        let other = BehaviorClipSyncPoints(points: [(3, 0.2)], length: 1)
        #expect(BehaviorClipSyncPoints.shared([walk, other]).isEmpty)
        let anchor = BehaviorSyncAnchor(ids: [0], segment: 0, fraction: 0.5)
        #expect(other.time(at: anchor) == nil)
        #expect(walk.anchor(at: 0.5, ids: []) == nil)
    }

    @Test func aClipKeepsAtMostEightPoints() {
        let points = (0 ..< 10).map { (id: $0, time: 1 - Float($0) / 10) }
        #expect(BehaviorClipSyncPoints(points: points, length: 1).points.map(\.id)
            == Array(0 ..< 8))
    }

    /// A clip reports its local time once it has run, and none before.
    @Test func aClipsLocalTimeIsKnownOnceItHasRun() throws {
        var table = BehaviorObjectTable()
        let root = table.add(
            BehaviorFixture.clipGenerator("walk", animationName: "walk"),
            at: 0x100
        )
        let graph = try BehaviorFixture.instance(
            root: root, table: table,
            clips: BehaviorClipTable(byName: ["walk": BehaviorFixture.splineClip()])
        )
        #expect(graph.clipPlayback.clipLocalTime(under: root) == nil)
        _ = graph.update(deltaTime: 0.1)
        let time = try #require(graph.clipPlayback.clipLocalTime(under: root))
        #expect(abs(time - 0.1) < 0.01)
    }

    /// Two sets match when their lengths, IDs, and times match.
    @Test func syncPointSetsCompareByLengthIdsAndTimes() {
        let one = BehaviorClipSyncPoints(
            points: [(id: 1, time: 0.2), (id: 2, time: 0.6)],
            length: 1
        )
        let same = BehaviorClipSyncPoints(
            points: [(id: 1, time: 0.2), (id: 2, time: 0.6)],
            length: 1
        )
        let later = BehaviorClipSyncPoints(
            points: [(id: 1, time: 0.3), (id: 2, time: 0.6)],
            length: 1
        )
        #expect(one == same)
        #expect(one != later)
        #expect(one != BehaviorClipSyncPoints(points: one.points, length: 2))
    }
}
