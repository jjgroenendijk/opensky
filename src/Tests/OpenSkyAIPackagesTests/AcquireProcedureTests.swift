// The Acquire procedure (docs/skyrim/ai/find-procedure.md#taking-what-it-found).

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct AcquireProcedureTests {
    private static let holder = PackageRuntimeFixture.key(0x10)
    private static let second = PackageRuntimeFixture.key(0x11)
    private static let apple = FormID(0x30)
    private static let barrel = SIMD3<Float>(400, 0, 0)
    private static let shelf = SIMD3<Float>(0, 900, 0)

    private static func machine(
        _ finds: [PackageFind], wanted: Int = 1, rules: PackageAcquireRules = .init(),
        onActors: Bool = false
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .acquire, center: .zero, destination: barrel)
        setup.finds = finds
        setup.targets = finds.map(\.reference)
        setup.targetPoints = finds.count > 1 ? [barrel, shelf] : []
        setup.activateTargets = finds.map { _ in PackageActivateTarget(isActor: onActors) }
        setup.activationCount = wanted
        setup.acquireRules = rules
        return PackageProcedureMachine(setup: setup)
    }

    private static func held(_ place: PackageFind.Place, count: Int = 1) -> PackageFind {
        PackageFind(reference: holder, item: apple, count: count, place: place)
    }

    /// A cook wants one apple, and a barrel holds five: it takes them all.
    @Test func aContainerGivesItsWholeCountAfterTheAction() {
        let find = Self.held(.openHolder, count: 5)
        var machine = Self.machine([find])
        #expect(machine.start() == [.pace(nil), .move(to: Self.barrel)])
        #expect(machine.isInActivateReach([101, 0, 0]))
        #expect(!machine.isInActivateReach([99, 0, 0]))
        #expect(machine.handle(.arrived) == [.stop])
        #expect(machine.handle(.faced) == [.playActivate(Self.holder)])
        #expect(machine.handle(.tick(0.75)).isEmpty)
        #expect(machine.handle(.tick(0.25)) == [.act(.take(find))])
        _ = machine.handle(.acted(.activated(count: 5)))
        #expect(machine.state == .complete)
    }

    @Test func anActorGetsNeitherTheActionNorTheWait() {
        let find = Self.held(.openHolder)
        var machine = Self.machine([find], onActors: true)
        _ = machine.start()
        _ = machine.handle(.arrived)
        #expect(machine.handle(.faced) == [.act(.take(find))])
    }

    @Test func ownItemsCountWithoutAWalk() {
        var enough = Self.machine([Self.held(.ownInventory, count: 3)], wanted: 3)
        #expect(enough.start().isEmpty)
        #expect(enough.state == .complete)
        var short = Self.machine([Self.held(.ownInventory, count: 2)], wanted: 3)
        #expect(short.start().isEmpty)
        #expect(short.state == .failed)
        var none = Self.machine([], wanted: 0)
        _ = none.start()
        #expect(none.state == .complete)
    }

    /// What was taken lowers the number, and the list goes on until it ends.
    @Test func itGoesOnUntilTheNumberIsReached() {
        let finds = [Self.held(.free, count: 2), PackageFind(reference: Self.second)]
        var machine = Self.machine(finds, wanted: 4)
        _ = machine.start()
        for event in [PackageProcedureEvent.arrived, .faced, .tick(1)] {
            _ = machine.handle(event)
        }
        #expect(machine.handle(.acted(.activated(count: 2)))
            == [.pace(nil), .move(to: Self.shelf)])
        for event in [PackageProcedureEvent.arrived, .faced, .tick(1)] {
            _ = machine.handle(event)
        }
        _ = machine.handle(.acted(.activated(count: 1)))
        #expect(machine.state == .failed)
    }

    @Test func aFailedTakeAndABlockedWalkGoToTheNextThing() {
        let finds = [Self.held(.free), PackageFind(reference: Self.second)]
        var machine = Self.machine(finds)
        _ = machine.start()
        #expect(machine.handle(.movementFailed) == [.pace(nil), .move(to: Self.shelf)])
        #expect(machine.handle(.movementFailed).isEmpty)
        #expect(machine.handle(.clock(hours: 10)).isEmpty)
        #expect(machine.handle(.clock(hours: 10.01)).isEmpty, "the blocked wait")
        #expect(machine.handle(.clock(hours: 10.03)) == [.move(to: Self.shelf)], "it asks again")
        for event in [PackageProcedureEvent.arrived, .faced, .tick(1), .acted(.failed)] {
            _ = machine.handle(event)
        }
        #expect(machine.state == .failed)
    }

    @Test(arguments: [
        (PackageFind.Place.owned, PackageAcquireRules(), PackageAcquireRules.Way?.none),
        (.owned, .init(steals: true), .sneak),
        (.carried, .init(steals: true), nil),
        (.carried, .init(pickpockets: true, kills: true), .sneak),
        (.carried, .init(kills: true), .fight),
        (.worn, .init(pickpockets: true), nil),
        (.worn, .init(kills: true), .fight),
        (.worn, .init(pickpockets: true, kills: true), .sneak),
        (.closedContainer, .init(steals: true), nil),
        (.closedContainer, .init(pickpockets: true), .walk),
        (.closedContainer, .init(kills: true), .walk)
    ])
    func thePackageDecidesWhatTheActorMayTake(
        place: PackageFind.Place, rules: PackageAcquireRules, way: PackageAcquireRules.Way?
    ) {
        #expect(rules.way(to: Self.held(place)) == way)
    }

    @Test func aThiefSneaksAndAKillerFights() {
        var thief = Self.machine([Self.held(.owned)], rules: .init(steals: true))
        #expect(thief.start() == [.pace(.sneak), .move(to: Self.barrel)])
        var killer = Self.machine([Self.held(.carried)], rules: .init(kills: true))
        #expect(killer.start() == [.act(.attack(Self.holder))])
        #expect(killer.handle(.acted(.done)).isEmpty)
        #expect(killer.handle(.tick(0)) == [.act(.attack(Self.holder))], "no wait, no time limit")
        var honest = Self.machine([Self.held(.owned)])
        #expect(honest.start().isEmpty)
        #expect(honest.state == .failed)
    }

    @Test func theInputsOfAnAcquireAreRead() {
        let list = [Self.held(.openHolder, count: 5)]
        let leaf = PackageProcedureLeaf(node: 0, kind: .acquire, inputIndexes: [2, 4, 11, 13, 15])
        let setup = PackageProcedureInputs(
            leaf: leaf,
            values: [4: .integer(3), 11: .boolean(true), 13: .boolean(false), 15: .boolean(true)],
            objectLists: [2: list], start: .zero, seed: 1
        ).build(resolver: AcquirePlaces()).setup
        #expect(setup.finds == list)
        #expect(setup.activationCount == 3)
        #expect(setup.acquireRules == PackageAcquireRules(steals: true, kills: true))
    }

    /// A missing "search own inventory" input searches it.
    @Test(arguments: [(nil, true), (true, true), (false, false)] as [(Bool?, Bool)])
    func aFindSearchesItsOwnInventoryUnlessItIsOff(input: Bool?, searches: Bool) {
        var values: [Int8: Package.DataValue] = [21: .boolean(true)]
        values[8] = input.map { .boolean($0) }
        let leaf = PackageProcedureLeaf(node: 0, kind: .find, inputIndexes: [0, 1, 2, 8, 21])
        let setup = PackageProcedureInputs(
            leaf: leaf, values: values, objectLists: [:], start: .zero, seed: 1
        ).build(resolver: AcquirePlaces()).setup
        #expect(setup.searchesOwnInventory == searches)
        #expect(setup.shufflesFinds)
    }

    @Test func aShuffledListKeepsOwnItemsFirst() {
        var setup = PackageProcedureSetup(kind: .find, center: .zero)
        setup.selector = Package.Target(rawKind: 2, value: 15, countOrDistance: 0)
        setup.shufflesFinds = true
        setup.seed = 7
        var machine = PackageProcedureMachine(setup: setup)
        let others = (0x20 ..< 0x30).map { PackageFind(reference: PackageRuntimeFixture.key($0)) }
        let own = Self.held(.ownInventory)
        _ = machine.start()
        _ = machine.handle(.acted(.found([own] + others)))
        #expect(machine.found.first == own)
        #expect(machine.found != [own] + others)
        #expect(others.allSatisfy(machine.found.contains))
    }
}

private struct AcquirePlaces: PackageInputResolving {
    func place(of _: Package.Location) -> PackagePlace? {
        nil
    }

    func reference(of _: Package.Target) -> ReferenceKey? {
        nil
    }

    func position(of _: ReferenceKey) -> SIMD3<Float>? {
        .zero
    }

    func patrolPath(from _: Package.Target) -> [SIMD3<Float>]? {
        nil
    }

    func seat(in _: ReferenceKey, animation _: UInt16) -> PackageSeat? {
        nil
    }
}
