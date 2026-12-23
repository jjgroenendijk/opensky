// Where a Travel ends, and the heading it ends with
// (docs/skyrim/ai/package-schedules.md#travel-arrival).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct TravelArrivalTests {
    private static let marker = PackageRuntimeFixture.key(0x900)
    private static let place = SIMD3<Float>(500, 0, 0)

    private static func machine(
        _ kind: PackageProcedureKind, _ change: (inout PackageProcedureSetup) -> Void = { _ in }
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: kind, center: place, radius: 300)
        change(&setup)
        return PackageProcedureMachine(setup: setup)
    }

    /// A Travel is done inside its area, though its walk would end at the centre.
    @Test func aTravelEndsInsideItsArea() {
        var machine = Self.machine(.travel)
        #expect(!machine.hasReachedArea(Self.place), "not walking yet")
        _ = machine.start()
        #expect(machine.hasReachedArea(Self.place + SIMD3(200, 200, 180)))
        #expect(!machine.hasReachedArea(Self.place + SIMD3(250, 250, 0)), "too far across")
        #expect(!machine.hasReachedArea(Self.place + SIMD3(0, 0, 181)), "too far up")
        var wait = Self.machine(.wait)
        _ = wait.start()
        #expect(!wait.hasReachedArea(Self.place))
    }

    /// Up to the base radius of its place a Travel walks to the centre.
    @Test(arguments: [
        (PackagePlaceReference.Kind.marker, Float(50)), (.furniture, 150), (.other, 100)
    ])
    func aTravelWithASmallRadiusEndsAtTheCentre(kind: PackagePlaceReference.Kind, base: Float) {
        for (radius, ends) in [(base, false), (base + 1, true)] {
            var machine = Self.machine(.travel) {
                $0.radius = radius
                $0.placeReference = PackagePlaceReference(key: Self.marker, kind: kind)
            }
            _ = machine.start()
            #expect(machine.hasReachedArea(Self.place) == ends)
        }
    }

    /// The Travel turns to the heading of its marker and is done in the same step.
    @Test func aTravelToAHeadingMarkerEndsWithOneTurn() {
        for (kind, turns) in [(PackageProcedureKind.travel, true), (.useIdleMarker, false)] {
            var machine = Self.machine(kind) {
                $0.placeReference = PackagePlaceReference(
                    key: Self.marker, kind: .marker, endHeading: 2
                )
            }
            _ = machine.start()
            #expect(machine.handle(.arrived) == (turns ? [.turn(toHeading: 2)] : []))
            #expect(machine.state == .complete)
        }
    }
}
