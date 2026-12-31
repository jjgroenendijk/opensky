// The Face Morphs readout shell: it acts on the playback of the selected actor only.

@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct FaceMorphCoordinatorTests {
    private final class World: FaceMorphWorld {
        var faceMorphSubject: FormID?
        var drifts = true
        let target = FakeFaceMorphTarget(targetNames: ["LookLeft", "LookRight"])
        lazy var playback = FaceMorphPlayback(
            actor: FormID(0x1A67), bindings: [ObjectIdentifier(target): target],
            pairedPaths: ["head.tri"], misses: [
                FaceMorphAssociationMiss(headPart: FormID(0x51), reason: "no TRI")
            ]
        )

        func faceMorphPlayback(for actor: FormID) -> FaceMorphPlayback? {
            actor == playback.actor ? playback : nil
        }

        func eyesDrift(on _: FormID) -> Bool {
            drifts
        }

        var faceMorphPlaybacks: [FaceMorphPlayback] {
            [playback]
        }
    }

    /// Eyes without a target stand still; with the setting off they look ahead.
    @Test func theEyesMoveOnlyWhileTheyDrift() {
        let world = World()
        let coordinator = FaceMorphCoordinator(world: world)
        coordinator.eyeRandom = { 0.99 }
        func look() -> Float {
            let weights = world.target.uploads.last ?? [:]
            return (weights["LookLeft"] ?? 0) + (weights["LookRight"] ?? 0)
        }
        world.drifts = false
        coordinator.tick(now: 1)
        coordinator.tick(now: 1.1)
        #expect(look() == 0)
        world.drifts = true
        coordinator.tick(now: 1.2)
        let moved = look()
        #expect(moved > 0)
        world.drifts = false
        coordinator.tick(now: 1.3)
        #expect(look() == moved)
        coordinator.eyeMovementEnabled = false
        coordinator.tick(now: 1.4)
        #expect(look() == 0)
    }

    @Test
    func noSubjectGivesTheEmptySnapshot() {
        let world = World()
        let coordinator = FaceMorphCoordinator(world: world)
        #expect(coordinator.faceMorphSnapshot == .empty)
        world.faceMorphSubject = FormID(0x99)
        #expect(coordinator.faceMorphSnapshot == .empty)
    }

    @Test
    func theSubjectsPlaybackIsReadAndWritten() {
        let world = World()
        world.faceMorphSubject = world.playback.actor
        let coordinator = FaceMorphCoordinator(world: world)
        coordinator.setFaceMorphWeight(0.5, target: "Aah")
        let snapshot = coordinator.faceMorphSnapshot
        #expect(snapshot.actor == world.playback.actor)
        #expect(snapshot.pairedPaths == ["head.tri"])
        #expect(snapshot.associationMisses == ["\(FormID(0x51)): no TRI"])
        #expect(snapshot.unknownTargetCount == 1)
    }

    /// The race menu pauses the animation clock, and the player's face still blinks: each
    /// blink gap asks for one random number.
    @Test
    func aMenuGivesOneFaceItsOwnTimeWhileTheOthersStandStill() {
        let world = World()
        let player = world.playback.actor
        let coordinator = FaceMorphCoordinator(world: world)
        var gaps = 0
        coordinator.random = {
            gaps += 1
            return 0
        }
        coordinator.tickInMenu(player, seconds: 1)
        #expect(gaps == 0, "no face has shown yet")
        coordinator.tick(now: 5)
        #expect(gaps == 1)
        for _ in 0 ..< 3 {
            coordinator.tick(now: 5)
            coordinator.tickInMenu(player, seconds: 0.6)
            coordinator.tickInMenu(FormID(0x99), seconds: 0.6)
        }
        #expect(gaps == 2, "a blink began and ended, and the next gap was drawn")
        coordinator.tick(now: 5.1)
        #expect(gaps == 2, "the face goes on from the menu's time")
    }
}
