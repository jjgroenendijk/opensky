// The last step of a tree stays after its success and is tested again at each update
// (docs/skyrim/ai/package-steps.md#a-repeat-of-the-last-step). Synthetic data only.

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageLastStepTests {
    private typealias Tree = PackageProcedureTreeTests

    private static let goal: SIMD3<Float> = [1000, 0, 0]
    private static let target = PackageRuntimeFixture.key(0x900)

    private var host = FakeTreeHost()

    private static func setup(
        _ kind: PackageProcedureKind, radius: Float = 100
    ) -> PackageProcedureSetup {
        PackageProcedureSetup(kind: kind, center: goal, destination: goal, radius: radius)
    }

    /// A machine that has succeeded.
    private static func done(_ setup: PackageProcedureSetup) -> PackageProcedureMachine {
        var machine = PackageProcedureMachine(setup: setup)
        machine.state = .complete
        return machine
    }

    private static func seen(_ distance: Float) -> PackageProcedureEvent {
        .sensed(PackageSenses(actor: .zero, watched: [distance, 0, 0], watchedGait: nil))
    }

    // MARK: - The tree

    @Test mutating func aTravelWalksBackAndThePackageEndsOnce() throws {
        var runner = try PackageTreeRunner(tree: PackageProcedureTree(branches: [
            Tree.branch("Sequence", children: 1), Tree.procedure("Travel", completes: true)
        ]), seed: 7)
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(runner.packageEnded)
        #expect(runner.runningNodes == [1])
        #expect(runner.mover == nil)
        #expect(runner.handle(.repeated(feet: .zero, sits: false), leaf: 1, host: &host).isEmpty)
        let far = PackageProcedureEvent.repeated(feet: [500, 0, 0], sits: false)
        #expect(runner.handle(far, leaf: 1, host: &host)
            == [.init(leaf: 1, command: .move(to: [1, 0, 0]))])
        #expect(runner.mover == 1)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(runner.mover == nil)
        #expect(runner.hasEnded)
        #expect(runner.travelsEnded == 1)
        #expect(!runner.goesOn)
    }

    @Test mutating func aRepeatThatFailsStartsItsStepAnew() throws {
        var runner = try PackageTreeRunner(tree: PackageProcedureTree(branches: [
            Tree.branch("Sequence", children: 1), Tree.procedure("Find", inputs: [0, 1, 2])
        ]), seed: 7)
        let find = PackageFind(reference: Self.target)
        _ = runner.start(host: &host)
        _ = runner.handle(.acted(.found([find])), leaf: 1, host: &host)
        #expect(runner.hasEnded)
        #expect(runner.objectLists[2] == [find])
        let again = runner.handle(.repeated(feet: .zero, sits: false), leaf: 1, host: &host)
        #expect(again.map(\.leaf) == [1], "it searches again")
        #expect(runner.objectLists[2]?.isEmpty == true)
        _ = runner.handle(.acted(.failed), leaf: 1, host: &host)
        #expect(runner.retries == [1])
        #expect(runner.goOn(host: &host).map(\.leaf) == [1])
        _ = runner.handle(.acted(.found([find])), leaf: 1, host: &host)
        #expect(runner.objectLists[2] == [find])
        #expect(runner.runningNodes == [1])
    }

    /// A change of level does not start the step again.
    @Test mutating func aStepThatIsOverStaysOverAtAnotherLevel() throws {
        var runner = try PackageTreeRunner(tree: PackageProcedureTree(branches: [
            Tree.branch("Sequence", children: 1), Tree.procedure("Travel")
        ]), seed: 7)
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(runner.changeLevel(host: &host).isEmpty)
        #expect(runner.running[1]?.machine.state == .complete)
    }

    // MARK: - The kinds

    @Test func onlyAnActorOutsideItsPlaceWalksBack() {
        for kind in [PackageProcedureKind.travel, .escort, .useWeapon, .useIdleMarker] {
            var machine = Self.done(Self.setup(kind))
            _ = machine.handle(.tick(1))
            #expect(machine.isRepeated)
            #expect(machine.handle(.repeated(feet: [910, 0, 90], sits: false)).isEmpty)
            #expect(machine.handle(.repeated(feet: [890, 0, 0], sits: false))
                == [.move(to: Self.goal)])
        }
        var above = Self.done(Self.setup(.travel))
        #expect(above.handle(.repeated(feet: [1000, 0, 101], sits: false))
            == [.move(to: Self.goal)])
        var small = Self.done(Self.setup(.travel, radius: 0))
        #expect(small.handle(.repeated(feet: [970, 0, 0], sits: false)).isEmpty)
        var elsewhere = Self.done(Self.setup(.travel))
        elsewhere.place.isElsewhere = true
        #expect(elsewhere.handle(.repeated(feet: Self.goal, sits: false))
            == [.move(to: Self.goal)])
        var placeless = PackageProcedureSetup(kind: .travel, center: Self.goal)
        placeless.walks = false
        var nowhere = Self.done(placeless)
        #expect(nowhere.handle(.repeated(feet: .zero, sits: false)).isEmpty)
    }

    /// The place moves with its reference, and its heading is asked for again.
    @Test func aTravelFollowsItsPlaceAndTurnsAgain() {
        var setup = Self.setup(.travel)
        setup.placeReference = PackagePlaceReference(
            key: Self.target, kind: .other, endHeading: 1
        )
        var machine = Self.done(setup)
        #expect(machine.handle(.repeated(feet: Self.goal, sits: false)) == [.face(heading: 1)])
        #expect(machine.needsPlace([3000, 0, 0]))
        #expect(machine.handle(.placed([3000, 0, 0], actor: Self.goal)).isEmpty)
        #expect(machine.handle(.repeated(feet: Self.goal, sits: false))
            == [.move(to: [3000, 0, 0])])
    }

    @Test func aSitGoesBackToItsSeat() {
        var machine = PackageProcedureMachine(setup: Self.setup(.sit))
        machine.state = .seated
        #expect(machine.handle(.repeated(feet: .zero, sits: true)).isEmpty)
        #expect(machine.handle(.repeated(feet: .zero, sits: false)) == [.move(to: Self.goal)])
    }

    /// Its attacks are counted, so it only walks back.
    @Test func aUseWeaponAttacksNoMore() {
        var machine = Self.done(Self.setup(.useWeapon))
        machine.barrage.done = 1
        _ = machine.handle(.repeated(feet: .zero, sits: false))
        #expect(machine.handle(.arrived).isEmpty)
        #expect(machine.state == .complete)
    }

    @Test func anActorAsTargetIsActivatedAgain() {
        var setup = Self.setup(.activate)
        setup.targets = [Self.target]
        setup.activateTargets = [PackageActivateTarget(isActor: true)]
        var machine = Self.done(setup)
        #expect(machine.followedTarget == Self.target)
        #expect(machine.handle(.targetMoved([2000, 0, 0])).isEmpty)
        #expect(machine.handle(.repeated(feet: Self.goal, sits: false))
            == [.move(to: [2000, 0, 0])])
        machine.state = .complete
        #expect(machine.handle(.repeated(feet: [1900, 0, 0], sits: false))
            == [.act(.activate(Self.target))])
        #expect(machine.handle(.acted(.activated(count: 1))).isEmpty)
        #expect(machine.state == .complete)

        setup.activateTargets = [PackageActivateTarget()]
        var object = Self.done(setup)
        #expect(!object.isRepeated)
        #expect(object.handle(.repeated(feet: .zero, sits: false)).isEmpty)
        #expect(object.handle(.tick(1)).isEmpty)
    }

    @Test func aWatcherGoesOnWhenItsTargetMoves() {
        var flee = Self.setup(.flee)
        flee.watched = Self.target
        flee.flag = true
        flee.far = 500
        var runner = Self.done(flee)
        #expect(runner.handle(Self.seen(600)).isEmpty)
        let isFleeing = runner.handle(Self.seen(400)).contains(where: \.isMove)
        #expect(isFleeing)

        var follow = Self.setup(.followTo)
        follow.watched = Self.target
        follow.far = 500
        var follower = Self.done(follow)
        #expect(follower.handle(Self.seen(400)).isEmpty)
        let isFollowing = follower.handle(Self.seen(600)).contains(where: \.isMove)
        #expect(isFollowing)

        var escort = Self.setup(.escort)
        escort.watched = Self.target
        escort.far = 500
        var guide = Self.done(escort)
        #expect(guide.handle(Self.seen(400)).isEmpty)
        #expect(guide.handle(Self.seen(600)).isEmpty)
        #expect(guide.state == .waiting, "it waits for its charge")
        var alone = Self.done(Self.setup(.flee))
        #expect(alone.handle(.sensed(PackageSenses(
            actor: .zero, watched: nil, watchedGait: nil
        ))).isEmpty)
    }

    // MARK: - Riders

    /// A rider sits 121 units above the marker its horse stands at.
    private static let saddle: SIMD3<Float> = [1000, 0, 121]

    @Test func aRiderThatArrivedAsksForNoNewWalk() {
        var machine = PackageProcedureMachine(setup: Self.setup(.travel, radius: 50))
        #expect(machine.start() == [.move(to: Self.goal)])
        _ = machine.handle(.arrived)
        #expect(machine.state == .complete)
        #expect(machine.handle(.repeated(feet: Self.saddle, sits: false)).isEmpty)
        #expect(machine.handle(.repeated(feet: Self.saddle, sits: false)).isEmpty)
        machine.place.walkIsDone = false
        #expect(
            machine.handle(.repeated(feet: Self.saddle, sits: false))
                == [.move(to: Self.goal)],
            "something else moved it"
        )
    }

    @Test func aWalkerThatStoodInsideWalksBackOnceItIsPushedOut() {
        var machine = PackageProcedureMachine(setup: Self.setup(.travel))
        _ = machine.start()
        _ = machine.handle(.arrived)
        #expect(machine.handle(.repeated(feet: Self.goal, sits: false)).isEmpty)
        #expect(machine.handle(.repeated(feet: [800, 0, 0], sits: false))
            == [.move(to: Self.goal)])
    }

    @Test func anEscortIsDoneOnlyInsideItsGoal() {
        var walker = PackageProcedureMachine(setup: Self.setup(.escort))
        _ = walker.start()
        _ = walker.handle(.arrived)
        #expect(walker.state == .waiting)
        #expect(!walker.hasReachedArea(Self.saddle))
        #expect(walker.hasReachedArea(Self.goal))
        _ = walker.handle(.arrived)
        #expect(walker.state == .complete)

        var setup = Self.setup(.escort)
        setup.watched = Self.target
        var rider = PackageProcedureMachine(setup: setup)
        _ = rider.start()
        _ = rider.handle(.arrived)
        let near = PackageSenses(actor: Self.saddle, watched: Self.goal)
        #expect(rider.handle(.sensed(near)).isEmpty)
        _ = rider.handle(.tick(1))
        #expect(rider.handle(.sensed(near)) == [.move(to: Self.goal)])
        _ = rider.handle(.arrived)
        _ = rider.handle(.sensed(PackageSenses(actor: Self.goal, watched: Self.goal)))
        #expect(rider.state == .complete)
    }

    @Test mutating func anotherWalkOfTheActorDropsTheFinishedOne() throws {
        var runner = try PackageTreeRunner(tree: PackageProcedureTree(branches: [
            Tree.branch("Sequence", children: 1), Tree.procedure("Travel", completes: true)
        ]), seed: 7)
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        let above = PackageProcedureEvent.repeated(feet: [1, 0, 121], sits: false)
        #expect(runner.handle(above, leaf: 1, host: &host).isEmpty)
        runner.forgetWalks()
        #expect(runner.handle(above, leaf: 1, host: &host).map(\.command)
            == [.move(to: [1, 0, 0])])
    }

    /// Two steps of one package share its walker, so the walk of one replaces that of the other.
    @Test mutating func aWalkOfAnotherStepReplacesTheFinishedOne() throws {
        var runner = try PackageTreeRunner(tree: PackageProcedureTree(branches: [
            PackageDetails.Branch(type: "Simultaneous", branchCount: 2, rootFlags: 2),
            Tree.procedure("Travel"), Tree.procedure("Travel")
        ]), seed: 7)
        _ = runner.start(host: &host)
        _ = runner.handle(.arrived, leaf: 1, host: &host)
        #expect(runner.running[1]?.machine.place.walkIsDone == true)
        runner.collect([.move(to: Self.goal)], from: 2)
        #expect(runner.running[1]?.machine.place.walkIsDone == false)
    }
}
