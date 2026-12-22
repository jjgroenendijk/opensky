// The drop places the readouts read from the camera, the collision, and a holder's place.

import Foundation
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyInventoryAdapters
import OpenSkyInventoryInterface
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct InventoryDropAdapterTests {
    private static let item = FormID(0x30)
    private static let cell = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
    /// Half the diagonal of the fixture's 4-unit bounds cube.
    private static let radius = 2 * Float(3).squareRoot()

    private let host = InventoryHost()
    private let runtime = FakeWorldItemRuntimePort()
    private let session = FakeGameSessionPort()
    private var adapter: InventoryWorldAdapter {
        InventoryWorldAdapter(game: host, stage: nil)
    }

    /// The player's eye is 112 above the origin and looks along +Y.
    init() throws {
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("Cup"))
            + ESMFixture.field("OBND", InventoryFixture.boundsData())
            + ESMFixture.field("DATA", InventoryFixture.valueWeightData(value: 1, weight: 1))
        let plugin = ESMFixture.tes4() + ESMFixture.topGroup(
            "MISC", contents: ESMFixture.record("MISC", formID: Self.item.rawValue, data: fields)
        )
        runtime.inventory.baselinesValue = try InventoryBaselineResolver.build(
            from: ESMFile(data: plugin)
        )
        runtime.dropDistance = 100
        host.fakeInventory.runtime = runtime
        host.fakeStreamer.currentCellLocation = Self.cell
        session.playerEyePosition = SIMD3(0, 0, 112)
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: .pi / 2, pitch: 0)
        // An observation carries the standard capsule.
        session.walkController.capsule = CombatActorObservation(key: .player, feet: .zero).capsule
        host.gameSession = session
    }

    private func isNear(_ lhs: SIMD3<Float>?, _ rhs: SIMD3<Float>) -> Bool {
        lhs.map { simd_distance($0, rhs) < 0.05 } ?? false
    }

    @Test func thePlayersDropFollowsTheLookAndTheFan() throws {
        let first = try #require(adapter.dropPlacement(of: Self.item))
        #expect(isNear(first.position, SIMD3(0, 100 + Self.radius, 112)))
        #expect(first.location == Self.cell)
        let halfWidth = asin(Self.radius / 100)
        #expect(abs((first.keptTurn ?? 0) - halfWidth) < 1e-4)
        runtime.keptDropTurn = first.keptTurn
        let second = try #require(adapter.dropPlacement(of: Self.item))
        #expect(second.position.x > 0)
        #expect(abs((second.keptTurn ?? 0) - 3 * halfWidth) < 1e-4)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: .player, feet: .zero, scale: 0.5
        )
        runtime.keptDropTurn = nil
        #expect(isNear(
            adapter.dropPlacement(of: Self.item)?.position, SIMD3(0, 50 + Self.radius, 112)
        ))
    }

    /// The nearer of a wall and the land stops the item one radius short.
    @Test func aWallOrTheLandStopsTheItem() {
        let collision = host.fakeStreamer.collision
        let wall = DynamicBodyScene.box(center: SIMD3(0, 65, 100), half: SIMD3(50, 5, 100))
        collision.collisionCandidatesResult = [wall]
        #expect(isNear(
            adapter.dropPlacement(of: Self.item)?.position, SIMD3(0, 60 - Self.radius, 112)
        ))
        collision.collisionCandidatesResult = []
        collision.sampleTerrainResult = TerrainGroundSample(height: 0, normal: SIMD3(0, 0, 1))
        let pitch: Float = -.pi / 3
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: .pi / 2, pitch: pitch)
        session.playerEyePosition = SIMD3(0, 0, 90)
        runtime.dropDistance = 200
        let travel = 90 / sin(-pitch) - Self.radius
        #expect(isNear(
            adapter.dropPlacement(of: Self.item)?.position,
            SIMD3(0, travel * cos(pitch), 90 + travel * sin(pitch))
        ))
    }

    /// A wall 10 units away on every side leaves no room past the player's own body.
    @Test func anItemWithNoFreePlaceGoesToTheFeet() {
        host.fakeStreamer.collision.collisionCandidatesResult = [
            DynamicBodyScene.box(center: SIMD3(0, 15, 100), half: SIMD3(50, 5, 100)),
            DynamicBodyScene.box(center: SIMD3(0, -15, 100), half: SIMD3(50, 5, 100)),
            DynamicBodyScene.box(center: SIMD3(15, 0, 100), half: SIMD3(5, 50, 100)),
            DynamicBodyScene.box(center: SIMD3(-15, 0, 100), half: SIMD3(5, 50, 100))
        ]
        #expect(isNear(
            adapter.dropPlacement(of: Self.item)?.position, SIMD3(0, 0, Self.radius)
        ))
    }

    /// A living actor stops the item with its capsule and its hit bodies; a corpse does not.
    @Test func aLivingActorStopsTheItem() throws {
        let free = SIMD3<Float>(0, 100 + Self.radius, 112)
        let actor = { (isDead: Bool) in
            CombatActorObservation(
                key: InventoryAdapterFixture.key, feet: SIMD3(0, 70, 50), isDead: isDead
            )
        }
        host.fakeActorWorld.combatActorsResult = [actor(false)]
        let stopped = try #require(adapter.dropPlacement(of: Self.item))
        #expect(stopped.position.y < 70 - Self.radius)
        host.fakeActorWorld.combatActorsResult = [actor(true)]
        #expect(isNear(adapter.dropPlacement(of: Self.item)?.position, free))
        host.fakeRagdollWorld.hitBodiesResult = [
            DynamicBodyScene.box(center: SIMD3(0, 42.5, 110), half: SIMD3(5, 2.5, 10))
        ]
        #expect(isNear(adapter.dropPlacement(of: Self.item)?.position, free))
        host.fakeActorWorld.combatActorsResult = [actor(false)]
        #expect(isNear(
            adapter.dropPlacement(of: Self.item)?.position, SIMD3(0, 40 - Self.radius, 112)
        ))
    }

    /// A holder drops from its stored place; a live actor from where it stands now.
    @Test func anotherHolderDropsFromItsPlace() throws {
        let key = InventoryAdapterFixture.key
        #expect(adapter.holderDropPlacement(of: key) == nil)
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.placementResult = try ReferencePlacement(
            state: ReferenceState(baseline: InventoryAdapterFixture.referenceEntry()),
            location: Self.cell
        )
        host.fakeScripts.bridge = bridge
        let stored = adapter.holderDropPlacement(of: key)
        #expect(isNear(stored?.position, SIMD3(0, 50, 30)))
        #expect(stored?.location == Self.cell)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: key, feet: SIMD3(10, 0, 0), heading: .pi / 2
        )
        let live = adapter.holderDropPlacement(of: key)
        #expect(isNear(live?.position, SIMD3(60, 0, 30)))
        #expect(live?.rotation.z == .pi / 2)
    }
}
