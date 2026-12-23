// `PLDT` kind 11 names another data input of the package; the place is near the reference
// that input names, with the location's radius (docs/skyrim/formats/packages.md). Synthetic inputs.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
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
            radius: 300,
            reference: PackagePlaceReference(key: InputResolver.marker, kind: .other)
        ))
    }

    @Test func anInputWithoutAReferenceGivesNoPlace() {
        let target = Package.Target(rawKind: 2, value: 0x29, countOrDistance: 0)
        #expect(Self.place(input: .target(target)) == nil)
    }

    private static func guardSetup(
        area: Package.Location, _ others: [Int8: Package.DataValue] = [:]
    ) -> PackageProcedureSetup {
        PackageProcedureInputs(
            leaf: PackageProcedureLeaf(node: 0, kind: .guardArea, inputIndexes: [0, 1, 2, 3]),
            values: [0: .location(area)].merging(others) { $1 },
            objectLists: [:], start: .zero, seed: 1
        ).build(resolver: InputResolver()).setup
    }

    /// A guard with no WarnOnlyRadius warns inside its area, and one with no
    /// ImmediateAttackRadius never attacks at once.
    @Test func aGuardsMissingRadiiComeFromItsArea() {
        let area = Package.Location(rawKind: 11, value: 4, radius: 300)
        let marker = Package.DataValue.target(
            Package.Target(rawKind: 0, value: 0x960, countOrDistance: 0)
        )
        let plain = Self.guardSetup(area: area, [4: marker])
        #expect(plain.center == SIMD3(5, 6, 7))
        #expect(plain.placeReference?.key == InputResolver.marker)
        #expect(plain.far == 300)
        #expect(plain.near == 0)
        #expect(plain.watched == nil)
        #expect(plain.suspect == nil)
        #expect(plain.areaCell == nil)
        let full = Self.guardSetup(area: area, [4: marker, 2: .float(900), 3: .float(100)])
        #expect(full.far == 900)
        #expect(full.near == 100)
        let faction = Package.Target(rawKind: 1, value: 0xDB1, countOrDistance: 0)
        let suspicious = Self.guardSetup(area: area, [4: marker, 1: .target(faction)])
        #expect(suspicious.suspect == faction)
        #expect(suspicious.watched == nil)
    }

    /// The inputs of a force greet: a topic or a subtype, the place it greets from, and the
    /// trigger place. `HELO` gives the normal greeting, and a place that is not found fails.
    @Test func aForceGreetReadsItsTopicAndPlaces() {
        func setup(_ topic: Package.DataValue, approach value: UInt32) -> PackageProcedureSetup {
            PackageProcedureInputs(
                leaf: PackageProcedureLeaf(
                    node: 0, kind: .forceGreet, inputIndexes: [0, 1, 2]
                ),
                values: [
                    0: topic,
                    1: .location(Package.Location(rawKind: 11, value: value, radius: 5000)),
                    2: .location(Package.Location(rawKind: 11, value: 4, radius: 500)),
                    4: .target(Package.Target(rawKind: 0, value: 0x960, countOrDistance: 0))
                ],
                objectLists: [:], start: .zero, seed: 1
            ).build(resolver: InputResolver()).setup
        }
        let forced = setup(.topic(FormID(0x40)), approach: 4)
        #expect(forced.greetingTopic == .topic(FormID(0x40)))
        #expect(forced.watched == .player)
        #expect(forced.radius == 500)
        #expect(forced.approach?.radius == 5000)
        #expect(!forced.lacksPlace)
        #expect(setup(.topicSubtype("HELO"), approach: 4).greetingTopic == nil)
        #expect(setup(.topicSubtype("TRES"), approach: 4).greetingTopic == .subtype("TRES"))
        #expect(setup(.topicSubtype("HELO"), approach: 7).lacksPlace)
    }

    private static func sandboxEnergy(input: Float?, own: Float?) -> Float? {
        var inputs = PackageProcedureInputs(
            leaf: PackageProcedureLeaf(
                node: 0, kind: .sandbox, inputIndexes: [0, 1, 2, 3, 4, 5, 6, 7, 8]
            ),
            values: input.map { [8: .float($0)] } ?? [:],
            objectLists: [:], start: .zero, seed: 1
        )
        inputs.ownEnergy = own
        return inputs.build(resolver: InputResolver()).setup.sandbox?.energy
    }

    /// An Energy input of 0 is an input too.
    @Test func theActorsOwnEnergyCountsOnlyWithoutAnInput() {
        #expect(sandboxEnergyPair(own: 80) == [80, 0])
        #expect(sandboxEnergyPair(own: 10) == [10, 0])
        #expect(Self.sandboxEnergy(input: nil, own: nil) == 50)
        #expect(Self.sandboxEnergy(input: 70, own: 10) == 70)
    }

    private func sandboxEnergyPair(own: Float) -> [Float?] {
        [Self.sandboxEnergy(input: nil, own: own), Self.sandboxEnergy(input: 0, own: own)]
    }

    @Test func aGuardOfACellHasNoCentre() {
        let cell = Package.Location(rawKind: 1, value: 0x800, radius: 0)
        #expect(Self.guardSetup(area: cell).areaCell == FormID(0x800))
    }
}
