// A towed cart on its tow line: it lags a horse that starts, stays within the hitch's play,
// and its wheels hold it after a stop and on a slope. See docs/skyrim/world/vehicles.md.

@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyWorldState
import simd
import Testing

struct VehicleTowDynamicsTests {
    private static let horse = ReferenceKey.plugin(name: "test.esm", objectID: 1)
    private static let cart = ReferenceKey.plugin(name: "test.esm", objectID: 2)
    private static let frame: Float = 1.0 / 60

    private static func towed(ground: @escaping (SIMD3<Float>) -> Float? = { _ in 0 })
        -> VehicleCore
    {
        var core = VehicleCore()
        core.tow(
            cart, by: horse,
            followerPose: ReferenceTransformOverride(position: [0, -200, 0]),
            carrierPose: ReferenceTransformOverride(position: .zero),
            ground: ground
        )
        return core
    }

    /// Each frame's gap from the cart to the horse, the cart's y, and where the horse ended.
    private struct Drive {
        var gaps: [Float] = []
        var cartY: [Float] = []
        var end: Float = 0
    }

    /// Steps the horse along +Y at `speed` for `seconds`.
    private static func drive(
        _ core: inout VehicleCore, from start: Float, speed: Float, seconds: Float,
        ground: (SIMD3<Float>) -> Float? = { _ in 0 }
    ) -> Drive {
        var horseY = start
        var drive = Drive()
        for _ in 0 ..< Int(seconds / frame) {
            horseY += speed * frame
            let horse = ReferenceTransformOverride(position: [0, horseY, 0])
            let poses = core.advance(base: { _ in horse }, ground: ground, dt: frame)
            let cart = poses[Self.cart]?.position ?? .zero
            drive.gaps.append(horseY - cart.y)
            drive.cartY.append(cart.y)
        }
        drive.end = horseY
        return drive
    }

    @Test func theCartLagsAHorseThatStartsAndStaysWithinThePlay() {
        var core = Self.towed()
        _ = Self.drive(&core, from: 0, speed: 0, seconds: 0.1)
        let run = Self.drive(&core, from: 0, speed: 150, seconds: 1)
        let play = VehicleTowSpring.vanilla.play
        #expect(run.gaps.contains { $0 > 200.5 }, "the cart falls behind at the start")
        #expect(run.gaps.allSatisfy { $0 <= 200 + play + 0.01 && $0 >= 200 - play - 0.01 })
        #expect(abs((run.gaps.last ?? 0) - 200 - play) < 0.01, "a moving cart hangs on the line")
        let moved = (run.cartY.last ?? 0) - run.cartY[run.cartY.count - 2]
        #expect(abs(moved - 150 * Self.frame) < 0.01, "and moves at its horse's speed")
    }

    /// A paused game still draws frames, with no time; they must not undo the lag.
    @Test func aFrameWithNoTimeKeepsTheCartWhereItStands() {
        var core = Self.towed()
        _ = Self.drive(&core, from: 0, speed: 0, seconds: 0.1)
        let run = Self.drive(&core, from: 0, speed: 150, seconds: 0.5)
        let lagged = run.gaps.last ?? 0
        let horse = ReferenceTransformOverride(position: [0, run.end, 0])
        let poses = core.advance(base: { _ in horse }, ground: { _ in 0 }, dt: 0)
        let still = run.end - (poses[Self.cart]?.position.y ?? 0)
        #expect(lagged > 200.5)
        #expect(abs(still - lagged) < 0.01, "the cart stays put on a frame with no time")
        let jumped = ReferenceTransformOverride(position: [0, run.end + 500, 0])
        let moved = core.advance(base: { _ in jumped }, ground: { _ in 0 }, dt: 0)
        #expect(abs(run.end + 500 - (moved[Self.cart]?.position.y ?? 0) - 200) < 0.01)
    }

    /// The horse of the opening ride stops over about 0.4 s, and its cart stops with it.
    @Test func theCartStopsWithAHorseThatSlowsDown() {
        var core = Self.towed()
        _ = Self.drive(&core, from: 0, speed: 0, seconds: 0.1)
        var run = Self.drive(&core, from: 0, speed: 125, seconds: 2)
        for step in 1 ... 24 {
            let speed = 125 * (1 - Float(step) / 24)
            run = Self.drive(&core, from: run.end, speed: speed, seconds: Self.frame * 1.5)
        }
        let stopped = Self.drive(&core, from: run.end, speed: 0, seconds: 3)
        let play = VehicleTowSpring.vanilla.play
        #expect(abs((stopped.gaps.first ?? 0) - 200 - play) < 1, "the line stays stretched")
        #expect(stopped.cartY.last == stopped.cartY.first, "and the wheels hold the cart")
    }

    @Test func theCartRollsUpToAHorseThatStopsAtOnce() {
        var core = Self.towed()
        _ = Self.drive(&core, from: 0, speed: 0, seconds: 0.1)
        let run = Self.drive(&core, from: 0, speed: 150, seconds: 2)
        let stopped = Self.drive(&core, from: run.end, speed: 0, seconds: 3)
        let play = VehicleTowSpring.vanilla.play
        #expect((stopped.cartY.max() ?? 0) > (run.cartY.last ?? 0) + 0.5)
        #expect(stopped.gaps.allSatisfy { $0 >= 200 - play - 0.01 }, "the shafts stop it")
    }

    @Test func aStandingCartMakesNoGroundSearchAndMovesAgainWithItsHorse() {
        var core = Self.towed()
        _ = Self.drive(&core, from: 0, speed: 0, seconds: 1)
        var searches = 0
        let counted: (SIMD3<Float>) -> Float? = { _ in
            searches += 1
            return 0
        }
        let standing = Self.drive(&core, from: 0, speed: 0, seconds: 0.5, ground: counted)
        #expect(searches == 0)
        #expect(abs((standing.gaps.last ?? 0) - 200) < 0.01)
        let moving = Self.drive(&core, from: 0, speed: 150, seconds: 0.5, ground: counted)
        #expect(searches > 0)
        #expect((moving.cartY.last ?? 0) > -190, "the cart starts 200 behind the horse")
    }

    @Test func aCartStandingOnASlopeRestsToo() {
        let slope: (SIMD3<Float>) -> Float? = { $0.y * 0.2 }
        var core = Self.towed(ground: slope)
        _ = Self.drive(&core, from: 0, speed: 0, seconds: 5, ground: slope)
        var searches = 0
        let counted: (SIMD3<Float>) -> Float? = { point in
            searches += 1
            return slope(point)
        }
        _ = Self.drive(&core, from: 0, speed: 0, seconds: 0.5, ground: counted)
        #expect(searches == 0)
    }

    @Test func theWheelsHoldACartOnASlopeAndASteepSlopeRollsItBack() {
        let slope: (SIMD3<Float>) -> Float? = { $0.y * 0.2 }
        var core = Self.towed(ground: slope)
        let rest = Self.drive(&core, from: 0, speed: 0, seconds: 3, ground: slope)
        #expect(abs((rest.gaps.last ?? 0) - 200) < 0.01)
        let steep: (SIMD3<Float>) -> Float? = { $0.y }
        var steepCore = Self.towed(ground: steep)
        let rolled = Self.drive(&steepCore, from: 0, speed: 0, seconds: 3, ground: steep)
        let gap = rolled.gaps.last ?? 0
        #expect(gap > 200.5 && gap <= 200 + VehicleTowSpring.vanilla.play + 0.01)
    }

    @Test func withoutATimeStepTheCartKeepsTheLinkDistance() throws {
        var core = Self.towed()
        let ahead = ReferenceTransformOverride(position: [0, 100, 0])
        let poses = core.advance(base: { _ in ahead }, ground: { _ in 0 })
        let cart = try #require(poses[Self.cart])
        #expect(simd_length(cart.position - [0, -100, 0]) < 0.01)
    }

    /// The hitch cannot move across its line, so a cart that starts off its horse's path is
    /// pulled onto it within a few line lengths, however long a frame lasts.
    @Test(arguments: [30, 60, 120])
    func aCartIsPulledOntoItsHorsesPathAtEveryFrameRate(rate: Int) throws {
        var core = Self.towed()
        let frame = 1 / Float(rate)
        var cart = ReferenceTransformOverride(position: [0, -200, 0])
        var horse = SIMD3<Float>.zero
        for _ in 0 ... 6 * rate {
            let pose = ReferenceTransformOverride(position: horse)
            cart = try #require(
                core.advance(base: { _ in pose }, ground: { _ in 0 }, dt: frame)[Self.cart]
            )
            horse.x += 150 * frame
        }
        let forward = VehicleCore.matrix(cart).columns.1
        // A trailer on a stretched line L that starts square to the path is at
        // tan(angle / 2) = exp(-distance / L).
        let line = 200 + VehicleTowSpring.vanilla.play
        let expected = line * sin(2 * atan(exp(-900 / line)))
        #expect(abs(-cart.position.y - expected) < 1, "200 units to the side at first")
        #expect(forward.x > 0.99, "and it points at its horse")
    }
}
