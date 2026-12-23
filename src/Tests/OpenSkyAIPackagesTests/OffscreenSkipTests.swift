// What a rest and a fast travel do to one unloaded actor
// (docs/skyrim/actors/unloaded-actors.md#time-skips).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct OffscreenSkipTests {
    private typealias Bench = OffscreenBench

    /// 900 game seconds are 45 real seconds at the default timescale.
    private static let step = PackageTimeSkip.rest(gameSeconds: 900, timescale: 20)

    @Test func aRestWalksByGameSecondsAndCountsRealOnes() {
        #expect(Self.step.walkSeconds == 900)
        #expect(Self.step.timerSeconds == 45)
        let trip = PackageTimeSkip.travel(seconds: 60, timescale: 20)
        #expect(trip.walkSeconds == 60)
        #expect(trip.timerSeconds == 60)
        #expect(trip.gameSeconds == 1200)
    }

    /// At 100 units a second, a step of a rest covers 90,000 units.
    @Test func aStepOfARestWalksFar() {
        var bench = Bench(
            .travel, [Bench.near(0x701)], place: Bench.outside(100_000, near: .marker)
        )
        bench.start()
        #expect(bench.update(skip: Self.step) == nil)
        #expect(bench.update(skip: Self.step) == nil)
        #expect(bench.here.point.x == 90000)
        #expect(bench.update(skip: Self.step) == nil)
        #expect(bench.here.point.x > 99900)
        #expect(bench.update(skip: Self.step) == .success)
    }

    /// The walk stops behind a door into a loaded cell, but not in a skip.
    @Test func aSkipWalksOnInsideLoadedCells() {
        for (skip, x) in [(Self.step, Float(965)), (nil, 500)] {
            var bench = Bench(
                .travel, [Bench.near(0x701)], place: Bench.outside(1000, near: .other)
            )
            bench.world.offscreenLoaded = true
            bench.world.offscreenPathPoints = [
                OffscreenPathPoint(place: Bench.outside(500), isArrival: true),
                OffscreenPathPoint(place: Bench.outside(1000))
            ]
            bench.start(at: Bench.room)
            bench.update(after: 100, skip: skip)
            bench.update(after: 100, skip: skip)
            #expect(abs(bench.here.point.x - x) < 1)
        }
    }

    @Test func aWaitCountsTheClockAndEndsWithoutATime() {
        var bench = Bench(.wait, [.float(60)])
        bench.start()
        #expect((0 ..< 3).map { _ in bench.update(skip: Self.step) } == [nil, nil, .success])
        var forever = Bench(.wait, [.float(0)])
        forever.start()
        #expect(forever.update(skip: Self.step) == nil)
        #expect(forever.update(skip: Self.step) == .success)
    }

    private static func patrol(repeats: Bool = false) -> OffscreenBench {
        var bench = Bench(.patrol, [Bench.target(0x701), .float(0), .boolean(repeats)])
        bench.world.offscreenStops = [
            OffscreenPatrolStop(place: Bench.outside(0)),
            OffscreenPatrolStop(place: Bench.outside(100), seconds: 2),
            OffscreenPatrolStop(place: Bench.outside(300))
        ]
        bench.start()
        return bench
    }

    /// 1 s of way, 2 s of idle, and 2 s of way: a skip of 4 s ends on the last marker.
    @Test func aPatrolJumpsFromMarkerToMarker() {
        var bench = Self.patrol()
        let trip = PackageTimeSkip.travel(seconds: 4, timescale: 20)
        #expect(bench.update(skip: trip) == nil)
        #expect(bench.here.point.x == 300)
        #expect(bench.update(skip: trip) == .success)

        var short = Self.patrol()
        #expect(short.update(skip: .travel(seconds: 2, timescale: 20)) == nil)
        #expect(short.here.point.x == 100)
        #expect(short.machine.timer == 1, "a second of its idle is over")
    }

    @Test func aPatrolStaysWithoutARouteOrWithADayAndMoreLeft() {
        var lost = Self.patrol()
        lost.world.hasOffscreenRoute = false
        #expect(lost.update(skip: Self.step) == nil)
        #expect(lost.here.point.x == 0)
        var late = Self.patrol()
        #expect(late.update(skip: .travel(seconds: 90000, timescale: 20)) == nil)
        #expect(late.here.point.x == 0)
        var empty = Self.patrol()
        empty.world.offscreenStops = []
        #expect(empty.update(skip: Self.step) == .failure)
        var turning = Self.patrol(repeats: true)
        #expect(turning.update(skip: .travel(seconds: 6, timescale: 20)) == nil)
        #expect(turning.machine.walksBack)
        #expect(turning.here.point.x == 100)
    }

    /// Reaching the player ends a rest, and nothing is activated.
    @Test func anActivateOnThePlayerStopsOnlyARest() {
        for (skip, stops) in [
            (Self.step, 1), (PackageTimeSkip.travel(seconds: 60, timescale: 20), 0), (nil, 0)
        ] {
            var bench = Bench(.activate, [Bench.target(0x14), .integer(1)])
            var place = Bench.outside(50)
            place.reference = PackagePlaceReference(key: .player, kind: .actor)
            bench.world.offscreenPlaces[0x14] = place
            bench.world.offscreenTargets[.player] = OffscreenTarget(place: place)
            bench.start()
            #expect(bench.update(skip: skip) == nil)
            #expect(bench.world.restStops == stops)
            #expect(bench.world.actions.isEmpty)
        }
    }

    // MARK: - Schedules

    private static func schedule(
        hour: Int8, minute: Int8 = -1, day: Int8 = -1
    ) -> Package.Schedule {
        Package.Schedule(
            month: -1, dayOfWeek: day, date: 0, hour: hour, minute: minute, durationMinutes: 60
        )
    }

    @Test func aScheduleStartedInTheSkippedTime() {
        let noon = GameClock(hour: 12)
        let hour = GameClock.secondsPerHour
        let start = noon.totalGameSeconds
        #expect(Self.schedule(hour: 12).lastStart(before: noon, within: hour) == start)
        #expect(
            Self.schedule(hour: 11, minute: 30).lastStart(before: noon, within: hour)
                == start - 1800
        )
        #expect(Self.schedule(hour: 11).lastStart(before: noon, within: hour) == nil)
        #expect(Self.schedule(hour: 13).lastStart(before: noon, within: hour) == nil)
        #expect(
            Self.schedule(hour: 13).lastStart(before: noon, within: 24 * hour)
                == start - 23 * hour
        )
        #expect(Package.Schedule.anytime.lastStart(before: noon, within: 48 * hour) == nil)
        let today = Int8(noon.packageWeekday)
        let other = (today + 3) % 7
        #expect(Self.schedule(hour: 12, day: today).lastStart(before: noon, within: hour) == start)
        #expect(Self.schedule(hour: 12, day: other).lastStart(before: noon, within: hour) == nil)
    }
}
