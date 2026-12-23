// The procedure machines of the kinds that act or watch: door locks, finds,
// acquire, wait, say, follow, flee, escort, use weapon, and force greet.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyPhysics
@testable import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

struct PackageProcedureKindTests {
    static let first = PackageRuntimeFixture.key(0x900)
    static let second = PackageRuntimeFixture.key(0x901)
    static let place = SIMD3<Float>(500, 0, 0)

    private static func machine(
        _ kind: PackageProcedureKind, _ change: (inout PackageProcedureSetup) -> Void = { _ in }
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: kind, center: place, radius: 300)
        change(&setup)
        return PackageProcedureMachine(setup: setup)
    }

    /// A Travel is done inside its area, though its walk would end at the centre.
    @MainActor @Test func aTravelEndsInsideItsArea() {
        var machine = Self.machine(.travel)
        #expect(!machine.hasReachedArea(Self.place), "not walking yet")
        _ = machine.start()
        #expect(machine.hasReachedArea(Self.place + SIMD3(200, 200, 90)))
        #expect(!machine.hasReachedArea(Self.place + SIMD3(250, 250, 0)), "too far across")
        #expect(!machine.hasReachedArea(Self.place + SIMD3(0, 0, 150)), "too far up")
        var wait = Self.machine(.wait)
        _ = wait.start()
        #expect(!wait.hasReachedArea(Self.place))
    }

    /// A shout acts where the actor stands, and asks again while the actor still turns.
    @Test func aShoutRetriesUntilTheCastStarts() {
        var machine = Self.machine(.shout) { $0.targets = [Self.first] }
        let shout = PackageProcedureCommand.act(.shout(
            nil, at: Self.first, options: ShoutPackageOptions()
        ))
        #expect(machine.start() == [shout])
        #expect(machine.handle(.acted(.retry(afterSeconds: 0.5))).isEmpty)
        #expect(machine.handle(.tick(0.25)).isEmpty)
        #expect(machine.handle(.tick(0.3)) == [shout])
        #expect(machine.handle(.acted(.lasts(seconds: 1.5))).isEmpty)
        _ = machine.handle(.tick(1.6))
        #expect(machine.isFinished)
    }

    @Test func lockDoorsActsWithoutAWalk() {
        var machine = Self.machine(.lockDoors)
        #expect(machine.start() == [.act(.setDoorsLocked(true, center: Self.place, radius: 300))])
        _ = machine.handle(.acted(.done))
        #expect(machine.state == .complete)
    }

    @Test func lockDoorsCarriesItsWarningOption() {
        var machine = Self.machine(.lockDoors) { $0.skipsWarning = true }
        #expect(machine.start() == [
            .act(.setDoorsLocked(true, warns: false, center: Self.place, radius: 300))
        ])
    }

    @Test func aFindThatFoundNothingLooksAgain() {
        let selector = Package.Target(rawKind: 2, value: 26, countOrDistance: 0)
        var machine = Self.machine(.find) { $0.selector = selector }
        let look = PackageProcedureCommand.act(.find(selector, center: Self.place, radius: 300))
        #expect(machine.start() == [look])
        _ = machine.handle(.acted(.found([])))
        #expect(machine.handle(.tick(2.9)).isEmpty)
        #expect(machine.handle(.tick(2.2)) == [look], "again after 3 to 5 seconds")
        _ = machine.handle(.acted(.found([Self.first])))
        #expect(machine.found == [Self.first])
        #expect(machine.state == .complete)
    }

    /// A place at a reference with radius 0 has the smallest radius of its kind, and a whole
    /// cell has no limit.
    @Test(arguments: [
        (PackagePlaceReference.Kind.marker, Float(50)), (.furniture, 150), (.other, 100)
    ])
    func aFindWithoutARadiusUsesTheSmallestOfItsPlace(
        kind: PackagePlaceReference.Kind, radius: Float
    ) {
        let selector = Package.Target(rawKind: 2, value: 26, countOrDistance: 0)
        var machine = Self.machine(.find) {
            $0.selector = selector
            $0.radius = 0
            $0.placeReference = PackagePlaceReference(key: Self.first, kind: kind)
        }
        #expect(machine.start()
            == [.act(.find(selector, center: Self.place, radius: radius))])
        var cell = Self.machine(.find) {
            $0.selector = selector
            $0.findsInWholeCell = true
        }
        #expect(cell.start()
            == [.act(.find(selector, center: Self.place, radius: .infinity))])
    }

    /// An Eat asks at each update until an idle plays, and never ends by itself.
    @Test func anEatAsksUntilItsIdlePlays() {
        var machine = Self.machine(.eat) { $0.walks = false }
        #expect(machine.start() == [.eat])
        #expect(machine.handle(.tick(0.1)) == [.eat])
        #expect(machine.handle(.eats).isEmpty)
        #expect(machine.handle(.tick(100)).isEmpty)
        #expect(machine.state == .eating)
        var hungry = Self.machine(.eat) { $0.walks = false }
        _ = hungry.start()
        _ = hungry.handle(.noFood)
        #expect(hungry.state == .failed)
    }

    @Test func acquireTriesTheNextItemWhenOneFails() {
        var machine = Self.machine(.acquire) { $0.targets = [Self.first, Self.second] }
        #expect(machine.start() == [.move(to: Self.place)])
        #expect(machine.handle(.arrived) == [.act(.pickUp(Self.first))])
        #expect(machine.handle(.acted(.failed)) == [.move(to: Self.place)])
        #expect(machine.handle(.arrived) == [.act(.pickUp(Self.second))])
        _ = machine.handle(.acted(.failed))
        #expect(machine.state == .failed)
    }

    @Test func aTimedWaitEndsAfterItsSeconds() {
        var machine = Self.machine(.wait) { $0.seconds = 2 }
        _ = machine.start()
        _ = machine.handle(.tick(1))
        #expect(machine.state == .waiting)
        _ = machine.handle(.tick(1.5))
        #expect(machine.state == .complete)
    }

    @Test func aSpokenLineLastsItsLength() {
        var machine = Self.machine(.say) { $0.watched = Self.first }
        #expect(machine.start() == [.act(.say(topic: nil, to: Self.first))])
        _ = machine.handle(.acted(.lasts(seconds: 2)))
        _ = machine.handle(.tick(1))
        #expect(machine.state == .acting(secondsRemaining: 1))
        _ = machine.handle(.tick(1))
        #expect(machine.state == .complete)
    }

    /// A follower walks once its target is out of range, and not again for a small step.
    @Test func aFollowerWalksAfterItsTarget() {
        var machine = Self.machine(.follow) {
            $0.watched = Self.first
            $0.far = 200
        }
        #expect(machine.start().isEmpty)
        let target = SIMD3<Float>(500, 0, 0)
        #expect(machine.handle(.sensed(.init(actor: .zero, watched: target)))
            == [.pace(.sprint), .move(to: target)])
        let step = SIMD3<Float>(550, 0, 0)
        #expect(machine.handle(.sensed(.init(actor: .zero, watched: step))).isEmpty)
        _ = machine.handle(.arrived)
        #expect(machine.state == .waiting)
    }

    @Test func aFleeRunsAwayUntilItIsFarEnough() {
        var machine = Self.machine(.flee) {
            $0.watched = Self.first
            $0.far = 1000
            $0.flag = true
        }
        _ = machine.start()
        let threat = SIMD3<Float>(100, 0, 0)
        #expect(machine.handle(.sensed(.init(actor: .zero, watched: threat)))
            == [.move(to: SIMD3(-1000, 0, 0))])
        let away = SIMD3<Float>(-1200, 0, 0)
        #expect(machine.handle(.sensed(.init(actor: away, watched: threat))) == [.stop])
        #expect(machine.state == .complete)
    }

    @Test func anEscortWaitsForItsCharge() {
        let goal = SIMD3<Float>(2000, 0, 0)
        var machine = Self.machine(.escort) {
            $0.watched = Self.first
            $0.destination = goal
            $0.far = 300
        }
        #expect(machine.start() == [.move(to: goal)])
        let behind = SIMD3<Float>(-500, 0, 0)
        #expect(machine.handle(.sensed(.init(actor: .zero, watched: behind))) == [.stop])
        let close = SIMD3<Float>(-100, 0, 0)
        #expect(machine.handle(.sensed(.init(actor: .zero, watched: close))) == [.move(to: goal)])
    }

    @Test func aRepeatFireAttackHoldsAfterItStarts() {
        var machine = Self.machine(.useWeapon) {
            $0.targets = [Self.first]
            $0.flag = true
            $0.startsCombat = true
        }
        _ = machine.start()
        #expect(machine.handle(.arrived) == [.act(.attack(Self.first, startsCombat: true))])
        _ = machine.handle(.acted(.done))
        #expect(machine.state == .waiting)
    }

    /// The greeter walks into its place round the player, stops there, and waits until the
    /// player stands in the trigger place.
    @Test func aGreeterWalksIntoItsPlaceAndWaitsForTheTrigger() {
        let topic = Package.GreetingTopic.topic(FormID(0x40))
        var machine = Self.machine(.forceGreet) {
            $0.watched = .player
            $0.greetingTopic = topic
            $0.approach = PackagePlace(
                point: .zero, radius: 200,
                reference: PackagePlaceReference(key: .player, kind: .other)
            )
        }
        #expect(machine.start().isEmpty)
        let outside = SIMD3<Float>(1000, 0, 0)
        let far = PackageSenses(actor: .zero, watched: outside)
        #expect(machine.handle(.sensed(far)) == [.move(to: outside)])
        #expect(machine.handle(.sensed(far)).isEmpty)
        #expect(machine.handle(.sensed(.init(actor: outside, watched: outside))) == [.stop])
        #expect(machine.state == .waiting)
        let inside = Self.place
        #expect(machine.handle(.sensed(.init(actor: inside, watched: inside)))
            == [.act(.forceGreet(topic: topic))])
        // The conversation could not open, so the actor asks again.
        _ = machine.handle(.acted(.retry(afterSeconds: 0)))
        _ = machine.handle(.tick(0.1))
        #expect(machine.handle(.sensed(.init(actor: inside, watched: inside)))
            == [.act(.forceGreet(topic: topic))])
        _ = machine.handle(.acted(.done))
        #expect(machine.state == .complete)
    }

    /// A blocked walk does not fail a force greet.
    @Test func aBlockedGreeterWalksAgain() {
        var machine = Self.machine(.forceGreet) {
            $0.watched = .player
            $0.approach = PackagePlace(point: Self.place, radius: 50)
        }
        _ = machine.start()
        let senses = PackageSenses(actor: .zero, watched: .zero)
        #expect(machine.handle(.sensed(senses)) == [.move(to: Self.place)])
        #expect(machine.handle(.movementFailed).isEmpty)
        #expect(machine.handle(.tick(0.1)) == [.move(to: Self.place)])
    }

    /// With the player as target, DialogueActivate walks up before it talks.
    @Test func aTalkerWalksUpToThePlayerFirst() {
        var machine = Self.machine(.dialogueActivate) {
            $0.targets = [.player]
            $0.watched = .player
        }
        #expect(machine.start().isEmpty)
        let player = SIMD3<Float>(1000, 0, 0)
        #expect(machine
            .handle(.sensed(.init(actor: .zero, watched: player))) == [.move(to: player)])
        let near = SIMD3<Float>(100, 0, 0)
        #expect(machine.handle(.sensed(.init(actor: .zero, watched: near)))
            == [.act(.talk(to: .player))])
    }

    @Test func everyCensusProcedureIsRunnable() {
        let names = [
            "UnlockDoors",
            "Find",
            "Acquire",
            "ForceGreet",
            "LockDoors",
            "Follow",
            "HoldPosition",
            "Guard",
            "Activate",
            "UseWeapon",
            "UseIdleMarker",
            "UseMagic",
            "Escort",
            "Orbit",
            "Shout",
            "KeepAnEyeOn",
            "Flee",
            "Hover",
            "Say",
            "FlightGrab",
            "FollowTo",
            "DialogueActivate"
        ]
        let runnable = PackageStore.runnableProcedures
        #expect(names.filter { !runnable.contains($0.lowercased()) }.isEmpty)
        #expect(PackageProcedureKind(name: "Teleport") == .unsupported("Teleport"))
    }
}
