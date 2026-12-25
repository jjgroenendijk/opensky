// PKRN chunk: the running steps of a package and the flight come back, and a session without them
// writes no chunk.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PackageProgressSaveTests {
    private let guardKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_B131)
    nonisolated private static let run = SavedPackageRun(
        package: FormID(0x130),
        steps: [
            SavedPackageStep(node: 3, stop: 2, walksBack: true),
            SavedPackageStep(node: 4, isWaiting: true, seconds: 2.5)
        ],
        branches: [SavedPackageBranch(node: 0, child: 1)], retries: [7]
    )

    @Test(arguments: [
        PackageProgressState(run: run), PackageProgressState(run: run, flies: true),
        PackageProgressState(run: nil, flies: false)
    ])
    func aPlaceInAPackageSurvivesAnEncodeAndDecode(state: PackageProgressState) throws {
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: guardKey, cell: .exterior(CellCoordinate(x: 5, y: -24)),
                    components: [state.erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("PKRN".utf8)) != nil)
        let file = try OpenSkySaveDecoder.decode(data)
        #expect(file.snapshot == original)
        #expect(file.snapshot[guardKey]?.component(PackageProgressState.self) == state)
    }

    @Test func whatAFindFoundSurvivesAnEncodeAndDecode() throws {
        let container = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_B200)
        var run = Self.run
        run.finds = SavedPackageFinds(
            lists: [
                2: [
                    SavedPackageFind(
                        reference: container, item: FormID(0x0006_4B2E), count: 5, place: 2
                    ),
                    SavedPackageFind(reference: container, count: 1, place: 1)
                ],
                -1: []
            ],
            targets: [SavedPackageTarget(node: 3, index: 1, taken: 2)]
        )
        let other = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_B132)
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: guardKey, cell: nil, components: [PackageProgressState(run: run).erased]
                ),
                OpenSkySaveFixture.entry(
                    key: other, cell: nil, components: [PackageProgressState(run: Self.run).erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let data = OpenSkySaveFixture.encode(original)
        #expect(data.range(of: Data("PKFN".utf8)) != nil)
        let snapshot = try OpenSkySaveDecoder.decode(data).snapshot
        #expect(snapshot[guardKey]?.component(PackageProgressState.self)?.run == run)
        #expect(snapshot[other]?.component(PackageProgressState.self)?.run == Self.run)
    }

    @Test func theWalkOfAnUnloadedActorSurvivesAnEncodeAndDecode() throws {
        var goal = SavedPackagePlace(
            location: .interior(FormID(0x0001_3A9E)), worldspace: nil, point: SIMD3(1, 2, 3)
        )
        goal.radius = 256
        goal.reference = SavedPackagePlace.Reference(key: guardKey, kind: 2, endHeading: 1.5)
        var start = SavedPackagePlace(
            location: .exterior(CellCoordinate(x: 5, y: -24)), worldspace: "Tamriel",
            point: SIMD3(20500, -98000, 7)
        )
        start.heading = 0.5
        var run = Self.run
        run.unloaded = SavedUnloadedRun(
            start: start,
            walk: SavedPackageWalk(goal: goal, radius: 35, points: [
                SavedPackageWalk.Point(place: start, isArrival: false),
                SavedPackageWalk.Point(place: goal, isArrival: true)
            ]),
            updatedAt: 86400.5, runs: true
        )
        var standing = Self.run
        standing.unloaded = SavedUnloadedRun(start: start, walk: nil, updatedAt: nil, runs: false)
        let other = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_B132)
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: guardKey, cell: nil, components: [PackageProgressState(run: run).erased]
                ),
                OpenSkySaveFixture.entry(
                    key: other, cell: nil, components: [PackageProgressState(run: standing).erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let snapshot = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original)).snapshot
        #expect(snapshot[guardKey]?.component(PackageProgressState.self)?.run == run)
        #expect(snapshot[other]?.component(PackageProgressState.self)?.run == standing)
    }

    nonisolated private static let bench = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x900)

    private static func sandbox() -> SavedPackageSandbox {
        let seat = SavedPackageSandbox.Seat(furniture: bench, index: 1, animation: 1)
        let marker = SavedPackageSandbox.Marker(reference: bench, point: SIMD3(4, 5, 6))
        var sandbox = SavedPackageSandbox(node: 4)
        var activity = SavedPackageSandbox.Activity(name: "sitting")
        activity.length = 0.5
        activity.hoursLeft = 0.25
        activity.seat = seat
        activity.seatUse = "sitting"
        activity.marker = marker
        sandbox.activity = activity
        sandbox.list = [.seat(seat), .marker(marker)]
        sandbox.listSeconds = 2.5
        sandbox.usedUp = [bench]
        sandbox.weights = ["sitting": 1, "wandering": 129]
        sandbox.hours = 34.5
        sandbox.slotDay = 1
        sandbox.servedSlot = 32
        sandbox.meals = [SavedPackageSandbox.Slot(start: 32, end: 33)]
        sandbox.nights = [SavedPackageSandbox.Slot(start: 22, end: 30)]
        return sandbox
    }

    @Test func theTreeOfAPackageSurvivesAnEncodeAndDecode() throws {
        var tree = SavedPackageTree(nodeCount: 12)
        tree.isCompleted = true
        tree.hasEnded = true
        tree.cursors = [0: 1, 5: 0]
        tree.live = [2: [3, 4]]
        tree.drawn = [6: [7]]
        tree.kept = [3]
        tree.done = [3]
        tree.unentered = [9]
        tree.held = [SavedPackageStep(node: 8, isWaiting: true, seconds: 1.5)]
        tree.barrages = [SavedPackageBarrage(node: 3, done: 2, attacksLeft: 1)]
        tree.sandboxes = [Self.sandbox(), SavedPackageSandbox(node: 10)]
        var run = Self.run
        run.tree = tree
        let other = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_B132)
        let original = OpenSkySaveFixture.snapshot(
            [
                OpenSkySaveFixture.entry(
                    key: guardKey, cell: nil, components: [PackageProgressState(run: run).erased]
                ),
                OpenSkySaveFixture.entry(
                    key: other, cell: nil, components: [PackageProgressState(run: Self.run).erased]
                )
            ],
            bystanderCell: OpenSkySaveFixture.riverwood
        )
        let snapshot = try OpenSkySaveDecoder.decode(OpenSkySaveFixture.encode(original)).snapshot
        #expect(snapshot[guardKey]?.component(PackageProgressState.self)?.run == run)
        #expect(snapshot[other]?.component(PackageProgressState.self)?.run == Self.run)
    }

    @Test func aPlaceWithoutACellFailsTheLoad() {
        var payload = BinaryWriter()
        payload.writeUInt32(1)
        payload.writeKey(guardKey)
        payload.writeCell(nil)
        payload.write(Data(count: 40))
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySavePackageUnloaded.decode(payload.data)
        }
    }

    /// An older save has no chunk and still loads.
    @Test func noPackageWritesNoChunk() throws {
        let data = OpenSkySaveFixture.encode(
            OpenSkySaveFixture.snapshot([], bystanderCell: OpenSkySaveFixture.riverwood)
        )
        #expect(data.range(of: Data("PKRN".utf8)) == nil)
        #expect(data.range(of: Data("PKFN".utf8)) == nil)
        #expect(data.range(of: Data("PKUN".utf8)) == nil)
        #expect(data.range(of: Data("PKTR".utf8)) == nil)
        #expect(try OpenSkySaveDecoder.decode(data).snapshot[guardKey] == nil)
    }

    @Test func anUnknownFlightFailsTheLoad() {
        var payload = BinaryWriter()
        payload.writeUInt32(1)
        payload.writeKey(guardKey)
        payload.writeCell(nil)
        payload.writeUInt8(3)
        payload.writeUInt8(0)
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySavePackageProgress.decode(payload.data)
        }
        var flag = BinaryWriter()
        flag.writeUInt32(1)
        flag.writeKey(guardKey)
        flag.writeCell(nil)
        flag.writeUInt8(0)
        flag.writeUInt8(2)
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySavePackageProgress.decode(flag.data)
        }
    }
}
