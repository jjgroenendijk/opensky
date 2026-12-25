// Current lists, water boxes, and the current's push on an actor.

import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
import simd
import Testing

struct WaterCurrentTests {
    private let havok = NIFCollisionModel.havokToEngineScale

    private func vector(_ value: SIMD3<Float>, _ last: Float = 0) -> CellExtras.WaterVelocity {
        CellExtras.WaterVelocity(velocity: value, unknown: last)
    }

    private func kind(_ code: Int32) -> Float {
        Float(bitPattern: UInt32(bitPattern: code))
    }

    @Test func aRiverListIsOneCurrentOverTheWholeBoxInGameUnits() {
        let currents = WaterCurrentList.decode([
            vector(SIMD3(2.54, 1.35, 0)), vector(SIMD3(0, 0, 0.5)), vector(.zero, kind(0))
        ])
        #expect(currents.count == 1)
        #expect(currents.first?.shape == .everywhere)
        #expect(currents.first?.angular == SIMD3(0, 0, 0.5))
        #expect(simd_distance(currents[0].linear, SIMD3(2.54, 1.35, 0) * havok) < 0.001)
    }

    @Test func aPlaneCurrentReadsFourVectorsAndAnUnknownKindStops() {
        let currents = WaterCurrentList.decode([
            vector(SIMD3(1, 0, 0)), vector(.zero, 0.5), vector(SIMD3(0, 0, 0), kind(3)),
            vector(SIMD3(0, 0, 1), 2),
            vector(.zero), vector(.zero), vector(.zero, kind(2))
        ])
        #expect(currents.count == 1)
        #expect(currents.first?.edgeStrength == 0.5)
        #expect(currents.first?.shape == .plane(
            point: .zero,
            normal: SIMD3(0, 0, 1),
            radius: 2 * havok
        ))
    }

    @Test func aShapedCurrentFadesFromItsCentreToItsEdgeStrength() {
        let current = WaterCurrent(
            shape: .cylinder(centre: .zero, radius: 100), linear: SIMD3(10, 0, 0),
            edgeStrength: 0.2
        )
        #expect(current.strength(at: .zero) == 1)
        #expect(abs((current.strength(at: SIMD3(50, 0, 0)) ?? 0) - 0.6) < 0.0001)
        #expect(current.strength(at: SIMD3(150, 0, 0)) == nil)
    }

    @Test func kindZeroCurrentsAddAndAShapedOneBlendsOverThem() {
        let currents = [
            WaterCurrent(shape: .everywhere, linear: SIMD3(10, 0, 0)),
            WaterCurrent(shape: .everywhere, linear: SIMD3(0, 10, 0)),
            WaterCurrent(shape: .cylinder(centre: .zero, radius: 100), linear: SIMD3(0, 0, 30))
        ]
        #expect(currents.velocity(at: SIMD3(200, 0, 0)) == SIMD3(10, 10, 0))
        let blended = currents.velocity(at: SIMD3(50, 0, 0))
        #expect(simd_distance(blended, SIMD3(5, 5, 15)) < 0.0001)
    }

    @Test func aPlaneCountsOnlyBehindItsNormal() {
        let plane = WaterCurrent(
            shape: .plane(point: .zero, normal: SIMD3(0, 0, 1), radius: 100), linear: SIMD3(1, 0, 0)
        )
        #expect(plane.strength(at: SIMD3(0, 0, -10)) != nil)
        #expect(plane.strength(at: SIMD3(0, 0, 10)) == nil)
    }

    @Test func aRadialCurrentTurnsAroundItsCentre() {
        let swirl = WaterCurrent(
            shape: .cylinder(centre: .zero, radius: 100), linear: SIMD3(10, 0, 0), isRadial: true
        )
        let velocity = swirl.velocity(at: SIMD3(50, 0, 0))
        #expect(simd_distance(velocity, SIMD3(0, 10, 0)) < 0.0001)
    }

    @Test func aMissingPlaneSpeedReadsSixAlongTheShapesYAxis() {
        let turned = float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)))
        let plane = WaterCurrentList.plane(
            shape: turned,
            boundRadius: 50,
            linear: nil,
            angular: nil
        )
        #expect(simd_distance(plane.linear, SIMD3(-6, 0, 0) * havok) < 0.01)
        guard case let .plane(point, _, radius) = plane.shape else {
            Issue.record("not a plane")
            return
        }
        #expect(abs(point.z - 0.5 * havok) < 0.001)
        #expect(radius == 50)
    }

    @Test func theHighestSurfaceWinsAndAPlaneBoxBlendsItsCurrentIn() throws {
        let low = try #require(WaterVolume(
            transform: matrix_identity_float4x4, halfExtents: SIMD3(100, 100, 50), surface: 50,
            currents: [WaterCurrent(shape: .everywhere, linear: SIMD3(10, 0, 0))]
        ))
        let high = try #require(WaterVolume(
            transform: matrix_identity_float4x4, halfExtents: SIMD3(100, 100, 50), surface: 60,
            currents: [WaterCurrent(shape: .everywhere, linear: SIMD3(20, 0, 0))],
            isDangerous: true
        ))
        let planes = try #require(WaterVolume(
            transform: matrix_identity_float4x4, halfExtents: SIMD3(100, 100, 100), surface: nil,
            currents: [WaterCurrent(
                shape: .plane(point: SIMD3(0, 0, 200), normal: SIMD3(0, 0, 1), radius: 1000),
                linear: SIMD3(0, 40, 0), edgeStrength: 1
            )]
        ))
        let reading = try #require(WaterVolumeSet(volumes: [low, high, planes]).candidates(
            at: SIMD3(0, 0, 0)
        ).sample(at: SIMD3(0, 0, 0)))
        #expect(reading.surface == 60)
        #expect(reading.isDangerous)
        #expect(reading.current == SIMD3(0, 40, 0))
        let above = WaterVolumeSet(volumes: [low]).candidates(at: SIMD3(0, 0, 500))
            .sample(at: SIMD3(0, 0, 500))
        #expect(above?.surface == 50)
        #expect(above?.current == .zero)
    }

    @Test func aStrongCurrentPushesInFullAndAWeakOneASwimmerOrAnActorInTheAir() {
        let strong = SIMD3<Float>(4 * havok, 0, 0)
        let wading = WaterPushActor(
            ownVelocity: .zero, isSwimming: false, isInAir: false, maximumSpeed: 300
        )
        #expect(WaterCurrentPush.velocity(current: strong, actor: wading) == strong)
        let weak = SIMD3<Float>(2 * havok, 0, 0)
        #expect(WaterCurrentPush.velocity(current: weak, actor: wading) == .zero)
        var swimmer = wading
        swimmer.isSwimming = true
        #expect(WaterCurrentPush.velocity(current: weak, actor: swimmer) == weak)
        var jumper = wading
        jumper.isInAir = true
        #expect(WaterCurrentPush.velocity(current: weak, actor: jumper) == weak)
        swimmer.ownVelocity = SIMD3(250, 0, 0)
        let capped = WaterCurrentPush.velocity(current: weak, actor: swimmer)
        #expect(abs(capped.x - 50) < 0.01)
        var fish = swimmer
        fish.race = WaterPushRace(strongCurrent: 3.75, isSwimOnly: true)
        #expect(WaterCurrentPush.velocity(current: strong, actor: fish) == .zero)
    }

    /// The sum of own movement and current is cut by limit / full length, its level parts only.
    @Test(arguments: [
        (SIMD3<Float>(290, 0, 400), SIMD3<Float>(10, 0, 0), SIMD3<Float>(-140, 0, 0)),
        (SIMD3(240, 0, 0), SIMD3(0, 0, 180), SIMD3(-40, 0, 180)),
        (SIMD3(400, 0, 0), SIMD3(10, 0, 0), SIMD3(-150, 0, 0)),
        (SIMD3(240, 0, 0), SIMD3(5, 0, 0), SIMD3(5, 0, 0))
    ])
    func aWeakCurrentCutsTheSumToTheLimit(
        own: SIMD3<Float>, current: SIMD3<Float>, push: SIMD3<Float>
    ) {
        let swimmer = WaterPushActor(
            ownVelocity: own, isSwimming: true, isInAir: false, maximumSpeed: 250
        )
        let added = WaterCurrentPush.velocity(current: current, actor: swimmer)
        #expect(simd_distance(added, push) < 0.01)
    }

    /// A placed water makes the actor wet, but the flag comes from the actor's own cell.
    @Test func theCellOfThePointDecidesTheDanger() throws {
        let box = try #require(WaterVolume(
            transform: MatrixMath.translation([4096, 100, 0]), halfExtents: [2000, 50, 100],
            surface: 100, currents: [], isDangerous: true
        ))
        var wet = WaterVolumeSet(volumes: [box])
        wet.cell = [0, 0]
        var hot = WaterVolumeSet.empty
        hot.cell = [1, 0]
        hot.isDangerousCell = true
        let safe = try #require([wet, hot].water(at: [4000, 100, 0]))
        let harmful = try #require([wet, hot].water(at: [4200, 100, 0]))
        #expect(!safe.endangers(feet: 0, height: 128))
        #expect(harmful.endangers(feet: 0, height: 128))
        #expect(!harmful.endangers(feet: 99, height: 128))
    }
}
