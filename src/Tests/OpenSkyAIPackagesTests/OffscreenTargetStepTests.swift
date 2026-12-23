// The cheap procedures that follow, use, or speak to something, and the change between the
// cheap and the full versions.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct OffscreenTargetStepTests {
    private typealias Bench = OffscreenBench

    @Test func aFollowerWalksUpWhenItsTargetIsFar() {
        var bench = Bench(
            .follow, [Bench.target(0x701), .float(100), .float(400)],
            place: Bench.outside(350, near: .actor)
        )
        bench.start()
        #expect(bench.update() == nil)
        #expect(bench.walk == nil, "within the maximum distance")
        bench.world.offscreenTargets[Bench.thing] = OffscreenTarget(place: Bench.outside(600))
        bench.update()
        bench.update(after: 10)
        #expect(abs(bench.here.point.x - 500) < 1, "it stops within the minimum distance")
        bench.world.offscreenTargets[Bench.thing] = OffscreenTarget(
            place: Bench.outside(600), isDead: true
        )
        #expect(bench.update() == .failure)
    }

    @Test func aFollowToEndsInItsPlace() {
        var bench = Bench(
            .followTo, [Bench.target(0x701), Bench.near(0x701)],
            place: Bench.outside(50, near: .actor)
        )
        bench.start()
        #expect(bench.update() == .success)
    }

    @Test func anEscortWaitsForItsChargeAndEndsWithIt() {
        var bench = Bench(
            .escort,
            [Bench.target(0x702), nil, Bench.near(0x701), nil, nil, .float(200)],
            place: Bench.outside(1000, near: .other)
        )
        bench.world.offscreenPlaces[0x702] = Bench.outside(-500)
        bench.world.offscreenPlaces[0x702]?.reference = PackagePlaceReference(
            key: Bench.other, kind: .actor
        )
        bench.world.offscreenTargets[Bench.other] = OffscreenTarget(place: Bench.outside(-500))
        bench.start()
        #expect(bench.update() == nil)
        #expect(bench.walk == nil, "the charge is too far behind")
        bench.world.offscreenTargets[Bench.other] = OffscreenTarget(place: Bench.outside(0))
        bench.update()
        #expect(bench.walk != nil)
        bench.here = Bench.outside(1000)
        #expect(bench.update() == nil)
        bench.world.offscreenTargets[Bench.other] = OffscreenTarget(place: Bench.outside(950))
        #expect(bench.update() == .success)

        var alone = Bench(.escort, [nil, nil, Bench.near(0x701)], place: Bench.outside(0))
        alone.start()
        #expect(alone.update() == .failure)
    }

    @Test func anActivateWalksIntoReachAndUsesAnObject() {
        var bench = Bench(
            .activate, [Bench.target(0x701), .integer(1)],
            place: Bench.outside(500, near: .other)
        )
        bench.start()
        #expect(bench.update() == nil)
        #expect(bench.update(after: 10) == nil)
        #expect(abs(bench.here.point.x - 200) < 1)
        #expect(bench.world.actions.isEmpty)
        #expect(bench.update() == .success)
        #expect(bench.world.actions == [.activate(Bench.thing)])
    }

    @Test func furnitureIsOnlyCountedAndALivingActorPassedOver() {
        var chair = Bench(
            .activate, [Bench.target(0x701), .integer(1)],
            place: Bench.outside(50, near: .furniture)
        )
        chair.start()
        #expect(chair.update() == .success)
        #expect(chair.world.actions.isEmpty)

        var actor = Bench(
            .activate, [Bench.target(0x701), .integer(1)], place: Bench.outside(50, near: .actor)
        )
        actor.start()
        #expect(actor.update() == .failure)
        #expect(actor.world.actions.isEmpty)

        var itself = Bench(.activate, [Bench.target(0, kind: 6), .integer(1)])
        itself.start()
        #expect(itself.update() == .success)
        var none = Bench(.activate, [Bench.target(0x701), .integer(0)])
        none.start()
        #expect(none.update() == .success)
    }

    /// A Find's list holds actors that carry the wanted object: only a dead one is searched.
    @Test func anActorOfAListIsUsedOnlyWhenItIsDead() {
        var bench = Bench(
            .acquire, [Bench.target(0x701)], place: Bench.outside(50, near: .actor)
        )
        bench.objectLists = [0: [PackageFind(reference: Bench.thing)]]
        bench.start()
        #expect(bench.update() == nil)
        bench.world.offscreenTargets[Bench.thing] = OffscreenTarget(
            place: Bench.outside(50, near: .actor), isDead: true
        )
        #expect(bench.update() == .success)
        #expect(bench.world.actions == [.activate(Bench.thing)])
    }

    /// No path leads to the first thing, so the actor goes to the next one, and then fails.
    @Test func aWalkThatCannotStartTakesTheNextTarget() {
        var bench = Bench(
            .acquire, [Bench.target(0x701)], place: Bench.outside(900, near: .other)
        )
        bench.world.offscreenTargets[Bench.other] = OffscreenTarget(
            place: Bench.outside(-900, near: .other)
        )
        bench.world.hasOffscreenRoute = false
        bench.objectLists = [0: [
            PackageFind(reference: Bench.thing), PackageFind(reference: Bench.other)
        ]]
        bench.start()
        #expect(bench.update() == nil)
        #expect(bench.walk?.goal.point.x == 900)
        #expect(bench.update() == nil)
        #expect(bench.walk?.goal.point.x == -900)
        #expect(bench.update() == .failure)
    }

    @Test func aFindKnowsOnlyItsNamedReference() {
        var named = Bench(.find, [nil, Bench.target(0x701)], place: Bench.outside(0, near: .other))
        named.start()
        #expect(named.update() == .success)
        #expect(named.machine.found.map(\.reference) == [Bench.thing])
        var type = Bench(.find, [nil, Bench.target(15, kind: 2)])
        type.start()
        #expect(type.update() == nil)
        var nothing = Bench(.find, [nil, nil])
        nothing.start()
        #expect(nothing.update() == .failure)
    }

    @Test func aLineRunsItsScriptsAndAGreetingEndsAtOnce() {
        var line = Bench(.say, [.topic(FormID(0x33))])
        line.start()
        #expect(line.update() == .success)
        #expect(line.world.offscreenLines == [FormID(0x33)])

        var far = Bench(
            .dialogueActivate, [Bench.target(0x701)], place: Bench.outside(800, near: .actor)
        )
        far.start()
        #expect(far.update() == .success)
        #expect(far.walk?.goal.point.x == 800, "one walk starts")
        far.here = Bench.outside(790)
        #expect(far.update() == .success)
        #expect(far.world.actions == [.talk(to: Bench.thing)])

        var greeting = Bench(.forceGreet, [.topic(FormID(0x33))])
        greeting.start()
        #expect(greeting.update() == .success, "also without a target")
    }

    @Test func doorsLockWithoutAWaitForStrangers() {
        var bench = Bench(.lockDoors, [Bench.near(0x701)], place: Bench.outside(0, near: .other))
        bench.start()
        _ = bench.update()
        guard case .setDoorsLocked(true, warns: false, _, _)? = bench.world.actions.first else {
            Issue.record("no lock was asked for")
            return
        }
    }

    @Test func theOtherProceduresDoNothing() {
        for kind in [PackageProcedureKind.guardArea, .keepAnEyeOn, .orbit, .hover] {
            var bench = Bench(kind, [Bench.near(0x701)], place: Bench.outside(900, near: .other))
            bench.start()
            #expect(bench.update() == nil)
            #expect(bench.walk == nil)
        }
        var seat = Bench(.sleep, [Bench.target(0x799)])
        seat.start()
        #expect(seat.update() == nil)
    }

    // MARK: - Changes of level

    @Test func timePassesOverMidnight() {
        #expect(OffscreenSchedule.realSeconds(from: nil, to: 100, timescale: 20) == 0)
        #expect(OffscreenSchedule.realSeconds(from: 40, to: 100, timescale: 20) == 3)
        #expect(OffscreenSchedule.realSeconds(from: 86390, to: 10, timescale: 20) == 1)
    }

    /// A patrol goes from marker to marker across a change of level, and its package neither
    /// begins again nor changes.
    @Test func aRunningPackageKeepsItsStepAcrossTheLevels() throws {
        let patrol = try PackageRuntimeFixture.package(
            id: 0x102, editorID: "Rounds", procedureNames: ["Patrol"],
            dataInputs: [Package.DataInput(index: 0, type: "SingleRef", value: .target(
                Package.Target(rawKind: 0, value: 0x701, countOrDistance: 0)
            ))]
        )
        let base = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x102])
        let world = FakePackageWorld()
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [patrol],
                actorTemplates: ActorTemplateResolver(actors: [0x600: base], leveledActors: [:])
            ), conditionFunctions: .standard)
        )
        let key = Bench.actor
        world.offscreenStops = FakePackageWorld.patrol.map { point in
            var place = Bench.outside(0)
            place.point = point
            return OffscreenPatrolStop(place: place, seconds: 100)
        }
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        world.feet = SIMD3(0, 5000, 0)
        coordinator.advance()
        coordinator.movementSettled(actor: key, reason: .arrival)
        #expect(world.moves == FakePackageWorld.patrol, "it walks to the second marker")
        #expect(world.scriptEvents == [.begin])

        world.residents = []
        world.offscreenActorList = [OffscreenActor(
            key: key, base: FormID(0x600), place: Bench.outside(0)
        )]
        for _ in 0 ... PackageCoordinator.departureGraceFrames {
            coordinator.advance(by: 1)
        }
        #expect(coordinator.offscreen.runs[key]?.execution.runner.primary?.pathIndex == 1)

        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        #expect(coordinator.offscreen.runs[key] == nil)
        #expect(world.moves == FakePackageWorld.patrol + [FakePackageWorld.patrol[1]])
        #expect(world.scriptEvents == [.begin], "the handover starts and ends nothing")
    }
}
