// FurnitureCoordinator: the player and packages share one set of seats; standing
// frees them, and `IsFurnitureInUse` tells a reserved seat from a used one.

@testable import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
final class FakeFurnitureWorld: FurnitureWorld {
    var seats: [ReferenceKey: [FurnitureSeat]] = [:]
    var positions: [ReferenceKey: SIMD3<Float>] = [:]
    var seated: [ReferenceKey: FurnitureOccupancy] = [:]
    var stoodAt: [ReferenceKey: SIMD3<Float>] = [:]
    var moved: [ReferenceKey: FurniturePose] = [:]
    var motions: [ReferenceKey: FurnitureMotionSample] = [:]
    var traits: [ReferenceKey: FurnitureActorTraits] = [:]
    var loadingExits: Set<ReferenceKey> = []
    /// Whether each stand-up played its exit idle.
    var exitIdles: [ReferenceKey: Bool] = [:]
    var special: Set<ReferenceKey> = []
    var ownedByOthers: Set<ReferenceKey> = []
    var viewYaw: Float?

    func furnitureSeats(of furniture: ReferenceKey) -> [FurnitureSeat]? {
        seats[furniture]
    }

    func furnitureActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>? {
        positions[actor]
    }

    var poses: [ReferenceKey: FurniturePose] = [:]
    var entry = FurnitureEntryChoice.noIdle

    func furnitureActorPose(_ actor: ReferenceKey) -> FurniturePose? {
        poses[actor]
    }

    func furnitureEntry(into _: PackageSeat, for _: ReferenceKey) -> FurnitureEntryChoice {
        entry
    }

    var keywords: [ReferenceKey: Set<FormID>] = [:]

    func furnitureActorHasKeyword(_ actor: ReferenceKey, _ keyword: FormID) -> Bool {
        keywords[actor]?.contains(keyword) == true
    }

    func furnitureActorTraits(_ actor: ReferenceKey) -> FurnitureActorTraits {
        traits[actor] ?? FurnitureActorTraits()
    }

    func furnitureIsSpecial(_ furniture: ReferenceKey) -> Bool {
        special.contains(furniture)
    }

    func furnitureOwnerAllows(_ actor: ReferenceKey, _ furniture: ReferenceKey) -> Bool {
        !ownedByOthers.contains(furniture)
    }

    func placeSeated(_ actor: ReferenceKey, in occupancy: FurnitureOccupancy) {
        if occupancy.isInstant, let refuseInstantEntry {
            refuseInstantEntry(actor)
            return
        }
        seated[actor] = occupancy
    }

    /// Set when the furniture has no instant idle.
    var refuseInstantEntry: ((ReferenceKey) -> Void)?

    func placeStanding(
        _ actor: ReferenceKey, from _: FurnitureOccupancy, exit: FurnitureExit?
    ) {
        seated[actor] = nil
        exitIdles[actor] = exit != nil
    }

    var repeatedExits: [ReferenceKey] = []

    func repeatExit(of actor: ReferenceKey) {
        repeatedExits.append(actor)
    }

    func furnitureExitIsLoading(_ actor: ReferenceKey) -> Bool {
        loadingExits.contains(actor)
    }

    var changing: [ReferenceKey: FurnitureUse.SitState] = [:]
    var takenOff: [ReferenceKey] = []

    func furnitureChange(of actor: ReferenceKey) -> FurnitureUse.SitState? {
        changing[actor]
    }

    func takeOffFurniture(_ actor: ReferenceKey) {
        takenOff.append(actor)
    }

    var instantExits: [ReferenceKey: ClipTrack] = [:]

    func furnitureInstantExit(of actor: ReferenceKey) -> ClipTrack? {
        instantExits[actor]
    }

    func furnitureMotion(of actor: ReferenceKey) -> FurnitureMotionSample? {
        motions[actor]
    }

    func moveFurnitureActor(_ actor: ReferenceKey, to pose: FurniturePose) {
        moved[actor] = pose
    }

    func finishStanding(_ actor: ReferenceKey, at pose: FurniturePose) {
        stoodAt[actor] = pose.root
    }

    func residentFurniture() -> [ReferenceKey] {
        Array(seats.keys)
    }

    func turnSeatedPlayerView(toYaw yaw: Float) {
        viewYaw = yaw
    }
}

@MainActor
struct FurnitureCoordinatorTests {
    let bench = ReferenceKey.plugin(name: "seat.esm", objectID: 10)
    let farChair = ReferenceKey.plugin(name: "seat.esm", objectID: 11)
    let farmer = ReferenceKey.plugin(name: "seat.esm", objectID: 2)

    /// A bench along x with two seats facing +y, entered from the front.
    private func world() -> FakeFurnitureWorld {
        let world = FakeFurnitureWorld()
        world.seats[bench] = [0, 100].map {
            FurnitureSeat(
                position: [$0, 0, 0], heading: 0, animationType: 1, keyword: nil, entryPoints: 1
            )
        }
        world.seats[farChair] = [FurnitureSeat(
            position: [0, 2000, 0], heading: 0, animationType: 1, keyword: nil, entryPoints: 1
        )]
        world.positions[.player] = [90, 30, 0]
        world.positions[farmer] = [0, 30, 0]
        return world
    }

    @Test func thePlayerTakesTheNearestFreeSeatAndStandsUpInFront() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let occupancy = try furniture.use(bench, by: .player).get()
        #expect(occupancy.seat.index == 1)
        #expect(occupancy.entry == 1)
        #expect(world.seated[.player] == occupancy)
        #expect(abs((world.viewYaw ?? 0) - .pi / 2) < 0.0001)
        #expect(furniture.use(bench, by: .player) == .failure(.alreadySeated))

        #expect(furniture.stand(.player))
        #expect(world.stoodAt[.player] == [100, FurnitureSeat.standDistance, 0])
        #expect(!furniture.isInUse(bench, marker: nil, ignoringReserved: false))
        #expect(!furniture.stand(.player))
    }

    @Test func aReservedSeatCountsOnlyUntilReservationsAreIgnored() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let reserved = try #require(furniture.reserve(in: bench, for: farmer, animation: 1))
        #expect(reserved.index == 0)
        #expect(furniture.isInUse(bench, marker: 0, ignoringReserved: false))
        #expect(!furniture.isInUse(bench, marker: 0, ignoringReserved: true))
        #expect(!furniture.isInUse(bench, marker: 1, ignoringReserved: false))

        furniture.sit(farmer, in: reserved)
        #expect(furniture.isInUse(bench, marker: nil, ignoringReserved: true))
        // The player cannot take the farmer's seat, so it gets the other one.
        world.positions[.player] = [0, 30, 0]
        #expect(try furniture.use(bench, by: .player).get().seat.index == 1)
        #expect(furniture.use(farChair, by: farmer) == .failure(.alreadySeated))
    }

    /// The 5 seconds start when the exit clip ends, and a new walk to the seat stops them.
    @Test func anNPCKeepsItsSeatForFiveSecondsAfterItGotUp() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let seat = try #require(furniture.reserve(in: farChair, for: farmer, animation: nil))
        _ = furniture.sitInstantly(farmer, in: seat)
        #expect(world.seated[farmer]?.isInstant == true)
        world.loadingExits = [farmer]
        #expect(furniture.stand(farmer))
        furniture.advance(by: 20)
        #expect(furniture.isLeavingSeat(farmer))
        world.loadingExits = []
        furniture.advance()
        furniture.advance(by: 4)
        furniture.releaseReservations(of: farmer)
        #expect(furniture.holds(seat, actor: farmer))
        #expect(furniture.reserve(in: farChair, for: .player, animation: nil) == nil)
        furniture.advance(by: 1)
        #expect(!furniture.holds(seat, actor: farmer))

        _ = furniture.sitInstantly(farmer, in: seat)
        furniture.stand(farmer)
        #expect(furniture.reserve(in: farChair, for: farmer, animation: nil) == seat)
        furniture.advance(by: 20)
        #expect(furniture.holds(seat, actor: farmer))
    }

    @Test func leavingAPackageBeforeSittingFreesTheReservation() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        _ = try #require(furniture.reserve(in: bench, for: farmer, animation: 1))
        furniture.releaseReservations(of: farmer)
        #expect(!furniture.isInUse(bench, marker: nil, ignoringReserved: false))
    }

    @Test func theSwitchKeepsActorsStanding() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        furniture.isEnabled = false
        #expect(furniture.use(bench, by: .player) == .failure(.disabled))
        let seat = try #require(furniture.reserve(in: bench, for: farmer, animation: 1))
        #expect(furniture.sit(farmer, in: seat) == nil)
        #expect(!furniture.isInUse(bench, marker: nil, ignoringReserved: false))
        #expect(world.seated.isEmpty)
    }

    @Test func sittingRotationTurnsTheSeatedViewAndEndsWithTheSeat() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        _ = try furniture.use(bench, by: .player).get()
        furniture.setSittingRotation(degrees: -90)
        #expect(abs((world.viewYaw ?? 0) - .pi) < 0.0001)
        furniture.setSittingRotation(degrees: -200)
        #expect(abs((world.viewYaw ?? 0) - .pi) < 0.0001, "the turn stops at 90 degrees")
        furniture.stand(.player)
        #expect(furniture.sittingRotation == 0)
    }

    @Test func theNearestFurnitureHasAFreeSeat() {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        #expect(furniture.nearestFurniture(to: farmer) == bench)
        world.seats[bench] = world.seats[bench]?.map {
            var off = $0
            off.isEnabled = false
            return off
        }
        #expect(furniture.nearestFurniture(to: farmer) == farChair)
    }

    /// A chair exit that steps 50 to the left and turns left, as `Chair_LeftExit` does.
    private static func leftExit(at fraction: Float) -> FurnitureMotionSample {
        FurnitureMotionSample(
            PathClipFixture.track(travel: SIMD2(-50, 0), turn: .pi / 2), elapsed: fraction
        )
    }

    @Test func anExitClipCarriesTheActorOutAndThenItStands() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let seat = try #require(furniture.reserve(in: bench, for: farmer, animation: 1))
        furniture.sit(farmer, in: seat)
        // The exit idle still loads, and the seat idle is over: the farmer stays on the seat.
        world.loadingExits = [farmer]
        world.motions[farmer] = Self.leftExit(at: 1)
        furniture.stand(farmer)
        #expect(world.moved[farmer] == FurniturePose(root: .zero, heading: 0))
        #expect(world.stoodAt[farmer] == nil)
        // The exit clip starts, and its graph sends the get-up event.
        #expect(!furniture.freeByGraph(farmer))
        world.loadingExits = []
        world.motions[farmer] = Self.leftExit(at: 0.5)
        furniture.advance()
        #expect(furniture.isLeavingSeat(farmer))
        let halfway = try #require(world.moved[farmer])
        #expect(simd_distance(halfway.root, [-25, 0, 0]) < 0.001)
        #expect(abs(halfway.heading + .pi / 4) < 0.001)
        #expect(world.stoodAt[farmer] == nil)

        // The idle is gone before the step that would see its last frame.
        world.motions[farmer] = nil
        furniture.advance()
        #expect(!furniture.isLeavingSeat(farmer))
        #expect(try simd_distance(#require(world.stoodAt[farmer]), [-50, 0, 0]) < 0.001)
    }

    @Test func anEntryClipStartsWhereItsMotionLeadsBackFrom() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let seat = try #require(furniture.reserve(in: bench, for: farmer, animation: 1))
        furniture.sit(farmer, in: seat)
        // `Chair_LeftEnter`: forward 50, then a left turn onto the seat.
        let enter = { (fraction: Float) in
            FurnitureMotionSample(
                PathClipFixture.track(travel: SIMD2(0, 50), turn: .pi / 2), elapsed: fraction
            )
        }
        world.motions[farmer] = enter(0)
        furniture.advance()
        let start = try #require(world.moved[farmer])
        #expect(simd_distance(start.root, [-50, 0, 0]) < 0.001)
        #expect(abs(start.heading - .pi / 2) < 0.001)
        world.motions[farmer] = nil
        furniture.advance()
        #expect(world.moved[farmer] == FurniturePose(root: .zero, heading: 0))
    }

    /// A script idle that moved the root off the seat.
    private static var reaction: FurnitureMotionSample {
        var reaction = FurnitureMotionSample(
            PathClipFixture.track(travel: SIMD2(13, -187)), elapsed: 1
        )
        reaction.isSeatClip = false
        return reaction
    }

    /// A script idle over the seat, as the Helgen reaction on the block: its root motion
    /// moves the actor from the seat, it keeps that place, and getting up places nothing.
    @Test func anIdleOverTheSeatMovesTheActorAndItStandsThere() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let seat = try #require(furniture.reserve(in: bench, for: farmer, animation: 1))
        furniture.sit(farmer, in: seat)
        world.motions[farmer] = Self.reaction
        furniture.advance()
        let moved = FurniturePose(root: [13, -187, 0], heading: 0)
        #expect(world.moved[farmer] == moved)
        world.motions[farmer] = nil
        furniture.advance()
        #expect(world.moved[farmer] == moved, "the clip's end holds the actor where it left it")
        #expect(furniture.isDisplaced(farmer))
        furniture.stand(farmer)
        #expect(!furniture.isDisplaced(farmer))
        #expect(world.stoodAt[farmer] == moved.root)
        #expect(!furniture.isLeavingSeat(farmer))
        #expect(furniture.displaced[farmer] == nil)
    }

    /// The graph's get-up event frees the seat with no exit idle, where the clip left
    /// the actor.
    @Test func theGraphFreesTheSeatWhereTheClipLeftTheActor() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let seat = try #require(furniture.reserve(in: bench, for: farmer, animation: 1))
        furniture.sit(farmer, in: seat)
        world.motions[farmer] = Self.reaction
        furniture.advance()

        #expect(furniture.freeByGraph(farmer))
        #expect(world.exitIdles[farmer] == false)
        #expect(world.stoodAt[farmer] == [13, -187, 0])
        #expect(!furniture.isInUse(bench, marker: nil, ignoringReserved: true))
        #expect(furniture.isInUse(bench, marker: nil, ignoringReserved: false), "it is kept")
        furniture.advance(by: KeptFurnitureSeat.seconds)
        #expect(!furniture.isInUse(bench, marker: nil, ignoringReserved: false))
        #expect(!furniture.isLeavingSeat(farmer))
        #expect(!furniture.freeByGraph(farmer))
    }
}

extension FurnitureCoordinatorTests {
    @Test func childrenUseOnlyChildFurnitureAndOnlyDragonsUsePerches() {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        world.traits[farmer] = FurnitureActorTraits(isChild: true)
        #expect(furniture.reserve(in: bench, for: farmer, animation: 1) == nil)
        world.seats[bench] = world.seats[bench]?.map {
            var seat = $0
            seat.rules = FurnitureRules(childCanUse: true)
            return seat
        }
        #expect(furniture.reserve(in: bench, for: farmer, animation: 1) != nil)

        world.seats[farChair] = world.seats[farChair]?.map {
            var perch = $0
            perch.rules = FurnitureRules(isPerch: true)
            return perch
        }
        #expect(furniture.use(farChair, by: .player) == .failure(.noFreeSeat))
        world.traits[.player] = FurnitureActorTraits(isDragon: true)
        #expect((try? furniture.use(farChair, by: .player).get()) != nil)
    }

    @Test func greetingStandsUpOnlyAMustExitToTalkSitter() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let seat = try #require(furniture.reserve(in: bench, for: farmer, animation: 1))
        furniture.sit(farmer, in: seat)
        #expect(!furniture.greet(farmer))
        world.seats[farChair] = world.seats[farChair]?.map {
            var bed = $0
            bed.rules = FurnitureRules(mustExitToTalk: true)
            return bed
        }
        furniture.stand(farmer)
        world.positions[farmer] = [0, 2000, 0]
        _ = try furniture.use(farChair, by: farmer).get()
        #expect(furniture.greet(farmer))
        #expect(furniture.occupancies[farmer] == nil)
    }
}

extension FurnitureCoordinatorTests {
    private static let area = SandboxSeatRequest(
        center: .zero, radius: 500, height: -100 ... 150,
        sits: true, sleeps: false, usesSpecialFurniture: false
    )

    @Test func aSandboxIsOfferedEachFreeSeatInItsArea() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let offers = furniture.sandboxOffers(for: farmer, in: Self.area)
        // The far chair is outside the area.
        let indices = offers.compactMap { offer -> Int? in
            guard case let .seat(furniture, index, _, _) = offer, furniture == bench else {
                return nil
            }
            return index
        }
        #expect(indices.count == offers.count && indices.first == 0)
        let first = try #require(furniture.sandboxSeat(for: farmer, in: bench, index: 0))
        #expect(first.furniture == bench && first.index == 0)
        let other = ReferenceKey.plugin(name: "seat.esm", objectID: 0xFFF)
        #expect(furniture.sandboxSeat(for: other, in: bench, index: 0) == nil)
        #expect(
            furniture.sandboxOffers(for: other, in: Self.area).count == offers.count - 1
        )
        #expect(furniture.sandboxSeat(for: farmer, in: bench, index: 99) == nil)
    }

    @Test func specialFurnitureGivesOneOffer() {
        let world = world()
        world.special = [bench]
        let area = SandboxSeatRequest(
            center: .zero, radius: 500, height: -100 ... 150,
            sits: false, sleeps: false, usesSpecialFurniture: true
        )
        let offers = FurnitureCoordinator(world: world).sandboxOffers(for: farmer, in: area)
        #expect(offers.count == 1)
    }

    @Test func aSandboxSkipsIgnoredSpecialAndOwnedFurniture() {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        world.special = [bench]
        #expect(furniture.sandboxOffers(for: farmer, in: Self.area).isEmpty)
        world.special = []
        world.ownedByOthers = [bench]
        #expect(furniture.sandboxOffers(for: farmer, in: Self.area).isEmpty)
        world.ownedByOthers = []
        world.seats[bench] = world.seats[bench]?.map {
            var seat = $0
            seat.rules = FurnitureRules(ignoredBySandbox: true)
            return seat
        }
        #expect(furniture.sandboxOffers(for: farmer, in: Self.area).isEmpty)
    }
}

extension FurnitureCoordinatorTests {
    @Test func thePlayerWithoutTheUseKeywordCannotSit() throws {
        let world = world()
        let npcKeyword = FormID(0x13794)
        world.seats[bench] = world.seats[bench]?.map {
            var seat = $0
            seat.rules.useKeyword = npcKeyword
            return seat
        }
        let furniture = FurnitureCoordinator(world: world)
        #expect(furniture.use(bench, by: .player) == .failure(.lacksKeyword))
        #expect(world.seated[.player] == nil)
        world.keywords[.player] = [npcKeyword]
        #expect(try furniture.use(bench, by: .player).get().seat.index == 1)
    }

    /// An instant use tells the world to skip the walk and the entry clip.
    @Test func anInstantUseMarksTheOccupancy() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        #expect(try furniture.use(bench, by: .player, instantly: true).get().isInstant)
        #expect(try !furniture.use(farChair, by: farmer).get().isInstant)
    }

    /// Furniture without an instant idle starts its normal entry, and the seat stays taken.
    @Test func aPackageSeatWithoutAnInstantIdleIsEnteredNormally() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        world.refuseInstantEntry = { furniture.vacate($0) }
        let seat = try #require(furniture.reserve(in: bench, for: farmer, animation: 1))
        let occupancy = try #require(furniture.sitInstantly(farmer, in: seat))
        #expect(!occupancy.isInstant)
        #expect(world.seated[farmer] == occupancy)
        #expect(furniture.isInUse(bench, marker: seat.index, ignoringReserved: true))
    }

    /// A hit on an actor that gets off picks its exit again; a normal get-up does not.
    @Test func aSecondHitRepeatsTheExit() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        _ = try furniture.use(bench, by: farmer).get()
        world.loadingExits = [farmer]
        #expect(furniture.stand(farmer, exit: .quick))
        #expect(world.repeatedExits.isEmpty)
        #expect(furniture.stand(farmer, exit: .quick))
        #expect(!furniture.stand(farmer))
        #expect(world.repeatedExits == [farmer])
    }
}

extension FurnitureCoordinatorTests {
    @Test func anActorStuckOnItsWayIsTakenOffAfterFifteenSeconds() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        _ = try furniture.use(bench, by: farmer).get()
        world.changing[farmer] = .readyToSit
        furniture.advance(by: 14)
        world.changing[farmer] = .readyToStand
        furniture.advance(by: 14)
        #expect(world.takenOff.isEmpty, "each change starts its own count")
        furniture.advance(by: 1)
        #expect(world.takenOff == [farmer])
    }

    @Test func aSeatedActorIsNeverStuck() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        _ = try furniture.use(bench, by: farmer).get()
        furniture.advance(by: 60)
        #expect(world.takenOff.isEmpty)
    }

    /// The player has the 15 s too, and the whole motion of the exit idle moves it.
    @Test func anExitThatHangsEndsWhereItsClipWouldHaveEnded() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        _ = try furniture.use(bench, by: .player).get()
        world.loadingExits = [.player]
        world.changing[.player] = .readyToStand
        world.instantExits[.player] = PathClipFixture.track(
            travel: SIMD2(0, 60), turn: 1, seconds: 2
        )
        furniture.stand(.player)
        furniture.advance(by: 14)
        #expect(furniture.isLeavingSeat(.player))
        furniture.advance(by: 1)
        #expect(!furniture.isLeavingSeat(.player))
        #expect(world.takenOff == [.player])
        #expect(world.stoodAt[.player] == [100, 60, 0])
    }

    /// The actor stays where it is, and the seat stays its own for 5 s.
    @Test func anEntryThatHangsMovesNobodyAndKeepsTheSeat() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        let seat = try furniture.use(farChair, by: farmer).get().seat
        world.changing[farmer] = .readyToSit
        furniture.advance(by: 15)
        #expect(world.takenOff == [farmer])
        #expect(world.stoodAt[farmer] == nil)
        #expect(furniture.occupancies[farmer] == nil)
        #expect(furniture.reserve(in: farChair, for: .player, animation: nil) == nil)
        furniture.advance(by: 5)
        #expect(!furniture.holds(seat, actor: farmer))
    }

    /// Only the player has a limit when the graph refused the entry.
    @Test func aRefusedEntryHoldsAnNPCAndLetsThePlayerGo() throws {
        let world = world()
        let furniture = FurnitureCoordinator(world: world)
        world.poses[.player] = FurniturePose(root: [90, 30, 0], heading: 1)
        for actor in [farmer, .player] {
            _ = try furniture.use(bench, by: actor).get()
            world.changing[actor] = .loading
        }
        furniture.advance(by: 2)
        #expect(world.takenOff.isEmpty)
        furniture.advance(by: 1)
        #expect(world.takenOff == [.player])
        #expect(world.stoodAt[.player] == [90, 30, 0])
        furniture.advance(by: 60)
        #expect(world.takenOff == [.player])
        #expect(furniture.occupancies[farmer] != nil)
    }
}
