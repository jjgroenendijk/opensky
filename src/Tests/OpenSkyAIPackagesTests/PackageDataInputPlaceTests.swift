// `PLDT` kind 11 names another data input of the package; the place is near the reference
// that input names, with the location's radius (docs/skyrim/formats/packages.md). Synthetic inputs.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

/// Names one reference for a target of kind 0 and places it at (5, 6, 7).
@MainActor
private struct InputResolver: PackageInputResolving {
    static let marker = PackageRuntimeFixture.key(0x960)

    func place(of _: Package.Location) -> PackagePlace? {
        nil
    }

    func reference(of target: Package.Target) -> ReferenceKey? {
        target.kind == .specificReference ? Self.marker : nil
    }

    func position(of _: ReferenceKey) -> SIMD3<Float>? {
        SIMD3(5, 6, 7)
    }

    func patrolPath(from _: Package.Target) -> [SIMD3<Float>]? {
        nil
    }

    func seat(in _: ReferenceKey, animation _: UInt16) -> PackageSeat? {
        nil
    }
}

@MainActor
struct PackageDataInputPlaceTests {
    private static func place(input: Package.DataValue) -> PackagePlace? {
        PackageProcedureInputs(
            leaf: PackageProcedureLeaf(node: 0, kind: .travel, inputIndexes: [0]),
            values: [
                0: .location(Package.Location(rawKind: 11, value: 1, radius: 300)),
                1: input
            ],
            objectLists: [:], start: .zero, seed: 1
        ).place(at: 0, resolver: InputResolver())
    }

    @Test func aDataInputLocationIsNearTheInputsReference() {
        let target = Package.Target(rawKind: 0, value: 0x960, countOrDistance: 0)
        #expect(Self.place(input: .target(target)) == PackagePlace(
            point: SIMD3(5, 6, 7),
            radius: 300
        ))
    }

    @Test func anInputWithoutAReferenceGivesNoPlace() {
        let target = Package.Target(rawKind: 2, value: 0x29, countOrDistance: 0)
        #expect(Self.place(input: .target(target)) == nil)
    }
}
