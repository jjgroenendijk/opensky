// Trap contact: a body that touches a character starts contact, repeats it every half
// second, and stops it once the body leaves. Rules: docs/skyrim/physics/traps.md#trap-contact.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
@testable import OpenSkyPhysics
import simd
import Testing

struct TrapContactTests {
    private static let trap = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x10)
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
    private static let scale = NIFCollisionModel.havokToEngineScale

    /// A 10-unit cube whose centre is `place`.
    private static func blade(
        at place: SIMD3<Float>, motion: Int32 = 4, velocity: SIMD3<Float>? = nil
    ) -> TrapBody {
        let pose = MatrixMath.placement(position: place, rotation: .zero, scale: 1)
        let shapes = StaticCollisionShape.placed(
            reference: FormID(0x10), transform: pose, geometry: .box(halfExtents: [5, 5, 5])
        )
        return TrapBody(
            shapes: shapes.map { TrapBodyShape(shape: $0, material: 7) }, centerOfMass: place,
            velocity: velocity, motionNumber: motion
        )
    }

    private struct Session {
        var tracker = TrapContactTracker()

        mutating func step(
            _ bodies: [Int: TrapBody], feet: SIMD3<Float>? = .zero, active: Bool = true,
            _ delta: Float
        ) -> [TrapContactEvent] {
            let targets = feet.map {
                [TrapContactTarget(
                    key: actor, feet: $0, capsule: .standard, isCapsuleActive: active
                )]
            } ?? []
            tracker.beginFrame(targets: targets, delta: delta)
            return tracker.step(trap: trap, bodies: bodies, targets: targets)
        }
    }

    private static func details(_ event: TrapContactEvent?) -> TrapHitDetails? {
        switch event {
        case let .start(_, hit), let .again(_, hit): hit
        case .stop, nil: nil
        }
    }

    @Test func contactStartsRepeatsAndStops() throws {
        var session = Session()
        let far = session.step([0: Self.blade(at: [200, 0, 60])], 0.1)
        #expect(far.isEmpty)
        let near = [0: Self.blade(at: [20, 0, 60])]
        let start = session.step(near, 0.1)
        #expect(start.count == 1)
        let hit = try #require(Self.details(start.first))
        #expect(simd_distance(hit.velocity * Self.scale, [-1800, 0, 0]) < 0.1)
        #expect(abs(hit.position.z * Self.scale) < 120)
        #expect(hit.material == 7)
        #expect(hit.motionNumber == 4)
        let early = session.step(near, 0.4)
        #expect(early.isEmpty)
        let repeated = session.step(near, 0.1)
        guard case .again = try #require(repeated.first) else {
            Issue.record("no repeat")
            return
        }
        let left = session.step([0: Self.blade(at: [200, 0, 60])], 0.1)
        #expect(left == [.stop(target: Self.actor)])
    }

    /// The example of the docs page: a blade at (4, 0, 0) and an actor at (1, 1, 0).
    @Test func aRepeatLeavesOutTheActorsOwnMovement() {
        #expect(TrapContactTracker.repeatVelocity(body: [4, 0, 0], actor: [1, 1, 0]) == [3, 0, 0])
        #expect(TrapContactTracker.repeatVelocity(body: .zero, actor: [1, 1, 0]) == [-1, -1, 0])
    }

    @Test func aVolumeGivesTheActorsMovementBack() throws {
        var session = Session()
        let gas = [0: Self.blade(at: [20, 0, 60], motion: TrapBody.volumeMotion)]
        _ = session.step([:], feet: [1, 0, 0], 0.1)
        let start = session.step(gas, 0.1)
        let hit = try #require(Self.details(start.first))
        #expect(simd_distance(hit.velocity * Self.scale, [10, 0, 0]) < 0.01)
    }

    @Test func aSimulatedBodyTellsItsOwnSpeed() throws {
        var session = Session()
        let log = [-1: Self.blade(at: [20, 0, 60], motion: 3, velocity: [0, 70, 0])]
        let start = session.step(log, 0.1)
        let hit = try #require(Self.details(start.first))
        #expect(simd_distance(hit.velocity * Self.scale, [0, 70, 0]) < 0.01)
    }

    @Test func eachBodyHasItsOwnContact() {
        var session = Session()
        let blade = Self.blade(at: [20, 0, 60])
        let both = session.step([0: blade, 1: blade], 0.1)
        #expect(both.count == 2)
        // A body that is gone ends its contact without an event; the other one goes on.
        let one = session.step([1: blade], 0.1)
        #expect(one.isEmpty)
        let again = session.step([0: blade, 1: blade], 0.1)
        #expect(again.count == 1)
    }

    @Test func aRagdollEndsTheContactAndADeathDropsIt() {
        var session = Session()
        let blade = [0: Self.blade(at: [20, 0, 60])]
        _ = session.step(blade, 0.1)
        let fallen = session.step(blade, active: false, 0.1)
        #expect(fallen == [.stop(target: Self.actor)])
        _ = session.step(blade, 0.1)
        let dead = session.step(blade, feet: nil, 0.1)
        #expect(dead.isEmpty)
    }

    @Test func aTrapThatLeftStartsFresh() {
        var session = Session()
        let blade = [0: Self.blade(at: [20, 0, 60])]
        _ = session.step(blade, 0.1)
        session.tracker.retain([])
        let fresh = session.step(blade, 0.1)
        #expect(Self.details(fresh.first)?.velocity == .zero)
    }

    @Test func aCharacterTouchesOnlyABodyInReach() throws {
        let capsule = PlayerCapsule.standard
        let edge = capsule.radius + 4
        let touch = try #require(
            Self.blade(at: [edge, 0, 60]).touch(by: capsule, feet: .zero)
        )
        #expect(abs(touch.position.x - (edge - 5)) < 0.1)
        #expect(Self.blade(at: [edge + 2, 0, 60]).touch(by: capsule, feet: .zero) == nil)
    }
}
