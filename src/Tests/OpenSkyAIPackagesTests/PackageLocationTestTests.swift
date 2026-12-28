// The place test of `GetWithinPackageLocation`
// (docs/skyrim/scripting/condition-functions-world.md#packages). Synthetic data only.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct PackageLocationTestTests {
    private static func holds(_ feet: SIMD3<Float>, kind: Int32, radius: Int32) -> Bool {
        PackageLocationTest.holds(
            feet, location: Package.Location(rawKind: kind, value: 0x700, radius: radius),
            place: PackagePlace(point: [1000, 0, 0], radius: radius)
        )
    }

    @Test func nearAReferenceTheRadiusIsAtLeastOneHundred() {
        #expect(Self.holds([1070, 0, 0], kind: 0, radius: 50))
        #expect(!Self.holds([1101, 0, 0], kind: 0, radius: 50))
        #expect(Self.holds([1290, 0, 0], kind: 0, radius: 300))
    }

    @Test(arguments: [Int32(2), 3])
    func nearTheStartOrEditorPlaceTheRadiusIsExact(kind: Int32) {
        #expect(Self.holds([1050, 0, 0], kind: kind, radius: 50))
        #expect(!Self.holds([1070, 0, 0], kind: kind, radius: 50))
    }

    @Test func theHeightIsTestedApartFromTheDistance() {
        #expect(Self.holds([1090, 0, 90], kind: 0, radius: 100))
        #expect(!Self.holds([1000, 0, -101], kind: 0, radius: 50))
        #expect(Self.holds([1000, 0, 250], kind: 0, radius: 300))
    }
}
