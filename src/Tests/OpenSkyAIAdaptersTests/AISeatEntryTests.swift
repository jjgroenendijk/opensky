// The entry a walk to a seat leads to (docs/skyrim/world/furniture.md#the-entry-point).

@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct AISeatEntryTests {
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let chair = ReferenceKey.plugin(name: "base.esm", objectID: 0x31)
    private static let seat = PackageSeat(furniture: chair, index: 0, seat: FurnitureSeat(
        position: .zero, heading: 0, animationType: 1, keyword: nil
    ))

    /// The entry is the passing one that starts nearest, and its clips load during the walk.
    @Test func aWalkToASeatTakesTheNearestPassingEntry() throws {
        let host = AIHost()
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        let adapter = AIWorldAdapter(game: host, stage: nil)
        let idles = try #require(host.fakeIdleWorld.idles as? FakeIdlePort)
        host.fakeWorldState.componentResult = ReferenceTransformOverride(position: [-90, 5, 0])
        let uses = [4, 8].map { side in
            FurnitureUse(
                sitState: .readyToSit, animationType: 1, entry: UInt32(side) << 16,
                furniture: Self.chair
            )
        }
        func motion(turn: Float) -> AnimationRootMotion {
            AnimationRootMotion(
                duration: 1, translations: [.init(time: 1, offset: [0, 52, 0])],
                rotations: [.init(
                    time: 1, rotation: simd_quatf(angle: turn, axis: SIMD3(0, 0, 1))
                )]
            )
        }
        idles.furnitureEntriesResult = nil
        #expect(adapter.worlds.packageSeatEntry(Self.actor, into: Self.seat) == .loading)
        idles.furnitureEntriesResult = [
            (uses[0], motion(turn: -.pi / 2)), (uses[1], motion(turn: .pi / 2))
        ]
        guard
            case let .chosen(entry) = adapter.worlds
                .packageSeatEntry(Self.actor, into: Self.seat)
        else {
            Issue.record("no entry")
            return
        }
        let root = Self.seat.seat.root
        #expect(entry.side == 8)
        #expect(simd_distance(entry.pose.root, root + SIMD3(-52, 0, 0)) < 0.01)
        #expect(idles.planFurnitureCalls.map(\.uses) == [[uses[1]]])
        #expect(host.fakeFurniture.planEntryCalls.map(\.entry) == [entry])

        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: SIMD3(1, 2, 3)
        )
        let worlds = adapter.furnitureWorlds
        #expect(worlds.furnitureActorPose(Self.actor)?.root == SIMD3(1, 2, 3))
        #expect(worlds.furnitureEntry(into: Self.seat, for: Self.actor) == .chosen(entry))

        idles.furnitureEntriesResult = []
        #expect(adapter.worlds.packageSeatEntry(Self.actor, into: Self.seat) == .noIdle)
        host.fakeFurniture.occupancies[Self.actor] = FurnitureOccupancy(seat: Self.seat, entry: 8)
        #expect(adapter.worlds.packageSeatEntry(Self.actor, into: Self.seat) == .noIdle)
        host.fakeFurniture.occupancies = [:]
        adapter.worlds.unseatPackageActor(Self.actor, from: nil)
        #expect(idles.planFurnitureCalls.last?.uses.isEmpty == true)
    }
}
