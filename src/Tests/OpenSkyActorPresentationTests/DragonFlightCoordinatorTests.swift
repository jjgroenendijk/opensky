// The free-flight shell: which dragons fly, forced orders, touchdown events, perches,
// the forced landings, and the actors that leave in the air.

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class FakeDragonFlightWorld: DragonFlightWorld {
    let dragonFlightSettings = DragonFlightSettings.standard
    var candidates: [DragonFlightCandidate] = []
    var held: [ReferenceKey] = []
    var released: [ReferenceKey] = []
    var raised: [String] = []
    var dust: [SIMD3<Float>] = []
    var lastMove: DragonFlightState?
    var perches: [DragonPerch] = []
    /// What the landing idle tree answers for a perch, keyed by nil for no perch.
    var treeEvents: [ReferenceKey?: String] = [:]

    func dragonFlightCandidates() -> [DragonFlightCandidate] {
        candidates
    }

    func dragonPerches() -> [DragonPerch] {
        perches
    }

    var landingMarkers: [DragonLandingMarker] = []

    func dragonLandingMarkers() -> [DragonLandingMarker] {
        landingMarkers
    }

    /// How the landing clip moves the root: z up.
    var clipTravel = SIMD3<Float>.zero

    /// Every passing landing idle for a perch, when one clip is not enough.
    var treeClips: [ReferenceKey?: [DragonLandingClip]] = [:]

    func landingClips(for _: ReferenceKey, perch: ReferenceKey?) -> [DragonLandingClip] {
        treeClips[perch]
            ?? treeEvents[perch]
            .map { [DragonLandingClip(event: $0, travel: clipTravel, seconds: 2)] }
            ?? []
    }

    /// What each take-off action's idle tree answers.
    var takeOffTrees: [String: [DragonLandingClip]] = [:]

    func takeOffClips(for _: ReferenceKey, action: String) -> [DragonLandingClip] {
        takeOffTrees[action] ?? []
    }

    /// The stored maximum height everywhere, or nil for none.
    var maxHeight: Float?

    func flightMaxHeight(at _: SIMD2<Float>) -> Float? {
        maxHeight
    }

    var reachedPackageTargets: [ReferenceKey] = []

    func flightReachedPackageTarget(_ actor: ReferenceKey) {
        reachedPackageTargets.append(actor)
    }

    func holdForFlight(_ actor: ReferenceKey) -> (feet: SIMD3<Float>, yaw: Float)? {
        held.append(actor)
        return candidates.first { $0.key == actor }.map { ($0.feet, $0.yaw) }
    }

    func moveFlying(
        _: ReferenceKey, state: DragonFlightState,
        inputs _: [(name: String, value: BehaviorVariableValue)]
    ) {
        lastMove = state
    }

    func releaseFromFlight(_ actor: ReferenceKey) {
        released.append(actor)
    }

    /// The graph's root travel each step; nil stands for a dragon with no graph.
    var rootTravel: GraphRootTravel?
    private(set) var collectingTravel: Bool?

    func flightRootTravel(of _: ReferenceKey, collecting: Bool) -> GraphRootTravel? {
        collectingTravel = collecting
        return rootTravel
    }

    func flightGroundHeight(at _: SIMD2<Float>) -> Float? {
        0
    }

    var heldKills: [ReferenceKey] = []

    func killHeldDragon(_ actor: ReferenceKey) {
        heldKills.append(actor)
    }

    func raiseFlightEvent(_ name: String, on _: ReferenceKey) {
        raised.append(name)
    }

    func playLandingDust(_: ReferenceKey, at point: SIMD3<Float>) {
        dust.append(point)
    }

    /// Whether the activate tree finds an idle for the instant entry.
    var entersInstantly = true
    var instantEntries: [ReferenceKey] = []
    var leftPerches: [ReferenceKey] = []

    func enterPerchInstantly(_: ReferenceKey, on perch: DragonPerch) -> Bool {
        instantEntries.append(perch.reference)
        return entersInstantly
    }

    func leavePerch(_ actor: ReferenceKey) {
        leftPerches.append(actor)
    }

    var recordedPerches: [ReferenceKey?] = []

    func recordPerch(_: ReferenceKey, on perch: DragonPerch?) {
        recordedPerches.append(perch?.reference)
    }
}

@MainActor
struct DragonFlightCoordinatorTests {
    private static let dragon = ReferenceKey.generated(7)

    private func setUp(
        _ change: (inout DragonFlightCandidate) -> Void = { _ in }
    ) -> (DragonFlightCoordinator, FakeDragonFlightWorld) {
        let world = FakeDragonFlightWorld()
        var candidate = DragonFlightCandidate(key: Self.dragon, feet: SIMD3(0, 0, 0), yaw: 0)
        change(&candidate)
        world.candidates = [candidate]
        return (DragonFlightCoordinator(world: world), world)
    }

    /// Steps the flight. The graph's perch state is stood in for: a dragon a perch clip
    /// brought onto its perch hears `FlightPerching`, as the vanilla graph raises it.
    private func tick(_ flight: DragonFlightCoordinator, seconds: Float) {
        for _ in 0 ..< Int(seconds * 30) {
            step(flight)
        }
    }

    private func step(_ flight: DragonFlightCoordinator) {
        flight.tick(deltaTime: 1.0 / 30)
        if flight.flights[Self.dragon]?.awaitsPerchState == true {
            flight.handle(DragonFlightGraphNames.perching, from: Self.dragon)
        }
    }

    @Test func anAirFightTakesOffAndCirclesTheTarget() {
        let (flight, world) = setUp {
            $0.fight = .air
            $0.target = SIMD3(1000, 0, 0)
        }
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.held == [Self.dragon])
        #expect(world.raised == ["TakeOff"])
        #expect(flight.phase(of: Self.dragon) == .takingOff)
        #expect(flight.flyingActors == [Self.dragon])
        tick(flight, seconds: 6)
        #expect(flight.phase(of: Self.dragon) == .cruising)
    }

    @Test func aFightOnTheGroundOrNoFightKeepsItDown() {
        let (flight, world) = setUp { $0.fight = .ground }
        tick(flight, seconds: 1)
        #expect(world.held.isEmpty)
        #expect(flight.flyingActors.isEmpty)
    }

    @Test func indoorsOrForbiddenByAScriptNoDragonFlies() {
        let changes: [(inout DragonFlightCandidate) -> Void] = [
            { $0.canFlyHere = false }, { $0.isAllowedToFly = false }, { $0.isRidden = true }
        ]
        for change in changes {
            let (flight, world) = setUp {
                $0.fight = .air
                $0.target = SIMD3(1000, 0, 0)
                change(&$0)
            }
            tick(flight, seconds: 1)
            #expect(world.held.isEmpty)
        }
    }

    @Test func aForcedLandingBringsItDownAndEndsTheOrder() {
        let (flight, world) = setUp()
        flight.order(.takeOff, for: Self.dragon)
        tick(flight, seconds: 8)
        #expect(flight.phase(of: Self.dragon) == .cruising)
        flight.order(.land, for: Self.dragon)
        tick(flight, seconds: 40)
        #expect(world.raised.contains("FlyStopDefault"))
        #expect(world.released == [Self.dragon])
        #expect(flight.phase(of: Self.dragon) == .grounded)
        #expect(flight.orders[Self.dragon] == nil)
    }

    @Test func clipEventsPlayDustAndTouchDown() {
        let (flight, world) = setUp()
        // The landing clip comes down 2,000 units, so the landing path ends that high.
        world.clipTravel = SIMD3(0, 0, -2000)
        #expect(flight.handle("FlightLandingEffect", from: Self.dragon))
        #expect(!flight.handle("WingFlapLeft", from: Self.dragon))
        flight.order(.takeOff, for: Self.dragon)
        tick(flight, seconds: 8)
        flight.order(.land, for: Self.dragon)
        for _ in 0 ..< 1200 where flight.phase(of: Self.dragon) != .landing {
            flight.tick(deltaTime: 1.0 / 30)
        }
        #expect(flight.phase(of: Self.dragon) == .landing)
        flight.handle("flightlandingeffect", from: Self.dragon)
        #expect(world.dust.count == 1 && world.dust.first?.z == 0)
        flight.handle("FlightForcefulLandStart", from: Self.dragon)
        #expect(world.released == [Self.dragon])
        #expect(world.lastMove?.feet.z == 0)
        #expect(flight.phase(of: Self.dragon) == .grounded)
    }

    @Test func anActorThatLeavesInTheAirDropsToTheGround() {
        let (flight, world) = setUp()
        flight.order(.takeOff, for: Self.dragon)
        tick(flight, seconds: 6)
        world.candidates = []
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.released == [Self.dragon])
        #expect(world.lastMove?.feet.z == 0)
        #expect(flight.flyingActors.isEmpty)
    }

    private static let tower = DragonPerch(
        reference: .generated(40), feet: SIMD3(2000, 0, 900), yaw: .pi
    )

    @Test func aPerchStageLandsOnAPerchFacingTheTargetAndLeavesForTheAir() {
        let (flight, world) = setUp {
            $0.fight = .air
            $0.target = SIMD3(0, 0, 0)
        }
        world.perches = [Self.tower]
        world.treeEvents = [Self.tower.reference: "FlyStopPerchTower"]
        tick(flight, seconds: 8)
        world.candidates[0].fight = .perch
        tick(flight, seconds: 60)
        #expect(flight.phase(of: Self.dragon) == .perched)
        #expect(world.raised.contains("FlyStopPerchTower"))
        #expect(world.lastMove?.feet == Self.tower.feet)
        #expect(flight.flights[Self.dragon]?.yaw == Self.tower.yaw)
        world.raised = []
        world.candidates[0].fight = .air
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.raised == ["TakeOff"])
        #expect(flight.phase(of: Self.dragon) == .takingOff)
    }

    /// A dragon whose 3D appears with a Sit package on a loaded perch takes the instant entry
    /// and starts there; it leaves the seat when it takes off for another goal.
    @Test func aDragonThatAppearsWithItsSitPackageStartsOnThePerch() {
        let (flight, world) = setUp { $0.packageFlight = .perch(Self.tower.reference) }
        world.perches = [Self.tower]
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.instantEntries == [Self.tower.reference])
        #expect(flight.phase(of: Self.dragon) == .perched)
        #expect(world.lastMove?.feet == Self.tower.feet)
        tick(flight, seconds: 2)
        #expect(world.instantEntries.count == 1, "only a new 3D takes the entry")
        world.candidates[0].packageFlight = .point(SIMD3(5000, 0, 0))
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.leftPerches == [Self.dragon])
        #expect(flight.phase(of: Self.dragon) == .takingOff)
    }

    /// The sit step records its perch once, and the record goes with the package or
    /// with the dragon's 3D.
    @Test func aDragonRecordsThePerchItsSitPackageHeadsFor() {
        let (flight, world) = setUp { $0.packageFlight = .perch(Self.tower.reference) }
        world.perches = [Self.tower]
        world.entersInstantly = false
        tick(flight, seconds: 1)
        #expect(world.recordedPerches == [Self.tower.reference])
        world.candidates[0].packageFlight = .point(SIMD3(5000, 0, 0))
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.recordedPerches == [Self.tower.reference, nil])
        world.candidates[0].packageFlight = .perch(Self.tower.reference)
        flight.tick(deltaTime: 1.0 / 30)
        world.candidates = []
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.recordedPerches == [Self.tower.reference, nil, Self.tower.reference, nil])
    }

    /// Without an idle for the entry, or for a dragon already loaded, it flies there.
    @Test func aRefusedInstantEntryFliesToThePerch() {
        let (flight, world) = setUp { $0.packageFlight = .perch(Self.tower.reference) }
        world.perches = [Self.tower]
        world.entersInstantly = false
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.instantEntries == [Self.tower.reference])
        #expect(flight.phase(of: Self.dragon) == .takingOff)
    }

    /// A hasty landing on a perch does not seat the dragon: it is on the ground, and the
    /// package takes it up again to land once more (docs/skyrim/world/dragon-flight.md).
    @Test func aHastyLandingOnAPerchTakesOffAgain() {
        let (flight, world) = setUp { $0.packageFlight = .point(SIMD3(3000, 0, 0)) }
        world.perches = [Self.tower]
        world.treeEvents = [Self.tower.reference: "FlyStopHastyVertical"]
        tick(flight, seconds: 30)
        world.reachedPackageTargets = []
        world.candidates[0].packageFlight = .perch(Self.tower.reference)
        var landed = false
        for _ in 0 ..< 60 * 30 where !landed {
            flight.tick(deltaTime: 1.0 / 30)
            landed = !world.released.isEmpty
        }
        #expect(landed)
        #expect(!world.reachedPackageTargets.contains(Self.dragon))
        world.raised = []
        flight.tick(deltaTime: 1.0 / 30)
        #expect(world.raised == ["TakeOff"])
    }

    /// Out of a fight, a package point takes it up and round the point, and the package's
    /// sit lands it on that perch. Each arrival is reported.
    @Test func aPackageFliesToItsPointThenOntoItsPerch() {
        let (flight, world) = setUp { $0.packageFlight = .point(SIMD3(3000, 0, 0)) }
        world.perches = [Self.tower]
        world.treeEvents = [Self.tower.reference: "FlyStopPerchTower"]
        tick(flight, seconds: 40)
        #expect(flight.phase(of: Self.dragon) == .cruising)
        #expect(world.reachedPackageTargets.contains(Self.dragon))
        let radius = flight.packageCircles[Self.dragon]?.radius ?? 0
        #expect(DragonFlightCoordinator.packageRadii.contains(radius))
        #expect(flight.packageRadius(of: Self.dragon, around: SIMD3(3000, 0, 0)) == radius)
        world.reachedPackageTargets = []
        world.candidates[0].packageFlight = .perch(Self.tower.reference)
        tick(flight, seconds: 60)
        #expect(flight.phase(of: Self.dragon) == .perched)
        #expect(world.lastMove?.feet == Self.tower.feet)
        #expect(world.reachedPackageTargets.contains(Self.dragon))
    }

    @Test func aPerchStageWithoutAPerchInReachHovers() {
        let (flight, world) = setUp {
            $0.fight = .air
            $0.target = SIMD3(0, 0, 0)
        }
        world.perches = [DragonPerch(reference: .generated(41), feet: SIMD3(9000, 0, 0), yaw: .pi)]
        tick(flight, seconds: 8)
        world.candidates[0].fight = .perch
        tick(flight, seconds: 4)
        #expect(flight.phase(of: Self.dragon) == .hovering)
    }

    /// Dragonrend sets no landing request: only the fight's own steps land the dragon.
    @Test func dragonrendAndADeathSetNoLandingRequest() {
        let (flight, world) = setUp {
            $0.fight = .air
            $0.target = SIMD3(1000, 0, 0)
        }
        tick(flight, seconds: 8)
        #expect(flight.holdsDeath(of: Self.dragon))
        flight.tick(deltaTime: 1.0 / 30)
        #expect(flight.landingRequests.isEmpty)
        #expect(flight.phase(of: Self.dragon).isFlying)
        #expect(world.heldKills.isEmpty)
    }

    /// A death tried in the air happens once the dragon is down.
    @Test func aDeathInTheAirWaitsUntilTheDragonIsDown() {
        let (flight, world) = setUp {
            $0.fight = .air
            $0.target = SIMD3(1000, 0, 0)
        }
        #expect(!flight.holdsDeath(of: Self.dragon), "a dragon on the ground dies at once")
        tick(flight, seconds: 8)
        #expect(flight.holdsDeath(of: Self.dragon))
        world.candidates[0].isInjured = true
        tick(flight, seconds: 40)
        #expect(flight.phase(of: Self.dragon) == .grounded)
        #expect(world.heldKills == [Self.dragon])
    }

    @Test func anInjuredDragonLandsBesideItsTarget() {
        let (flight, world) = setUp {
            $0.fight = .air
            $0.target = SIMD3(1000, 0, 0)
        }
        tick(flight, seconds: 8)
        world.candidates[0].isInjured = true
        tick(flight, seconds: 40)
        #expect(world.raised.contains("FlyStopDefault"))
        #expect(flight.phase(of: Self.dragon) == .grounded)
    }
}

extension DragonFlightCoordinatorTests {
    /// The forced marker at any distance; else the nearest marker within 6000 flat of the
    /// player for an injured dragon; else the ground under the player.
    @Test func theCombatLandStepPicksItsMarker() {
        let (flight, _) = setUp { _ in }
        var dragon = DragonFlightCandidate(key: Self.dragon, feet: SIMD3(0, 0, 2000), yaw: 0)
        dragon.isInjured = true
        dragon.playerFeet = SIMD3(10000, 0, 0)
        let near = DragonLandingMarker(position: SIMD3(12000, 0, 50), isCrash: true)
        let far = DragonLandingMarker(position: SIMD3(17000, 0, 0), isCrash: false)
        let byDragon = DragonLandingMarker(position: SIMD3(100, 0, 0), isCrash: false)
        flight.landingMarkers = [far, byDragon, near]
        #expect(flight.combatLanding(for: dragon) == .ground(near.position, .crash))
        flight.landingMarkers = [far, byDragon]
        #expect(flight.combatLanding(for: dragon) == .ground(dragon.playerFeet))
        dragon.isInjured = false
        #expect(flight.combatLanding(for: dragon) == .ground(byDragon.position))
        dragon.forcedLandingMarker = SIMD3(90000, 0, 0)
        #expect(flight.combatLanding(for: dragon) == .ground(SIMD3(90000, 0, 0)))
    }

    /// The ground stage of a fight is the ground attack: a hasty landing on the target.
    @Test func theGroundAttackLandsHastilyOnTheTarget() {
        let (flight, _) = setUp { _ in }
        var dragon = DragonFlightCandidate(key: Self.dragon, feet: SIMD3(0, 0, 2000), yaw: 0)
        dragon.fight = .ground
        dragon.target = SIMD3(500, 0, 0)
        #expect(flight.goal(for: dragon) == .ground(SIMD3(500, 0, 0), .hasty))
    }

    @Test func aDeadDragonOnTheGroundDoesNotTakeOff() {
        let (flight, world) = setUp {
            $0.isDead = true
            $0.fight = .air
            $0.target = SIMD3(1000, 0, 0)
        }
        tick(flight, seconds: 1)
        #expect(world.held.isEmpty)
    }
}

/// Which landing and take-off clips clear the stored maximum heights.
extension DragonFlightCoordinatorTests {
    /// The tower default, the tower vertical, then the hasty vertical landing.
    private static let towerClips = [
        DragonLandingClip(event: "FlyStopPerchTower", travel: SIMD3(0, 2048, -2048), seconds: 1.3),
        DragonLandingClip(
            event: "FlyStopPerchTowerVertical",
            travel: SIMD3(0, 0, -2048),
            seconds: 1.3
        ),
        DragonLandingClip(event: "FlyStopHastyVertical", travel: SIMD3(0, 0, -2048), seconds: 1.3)
    ]

    /// The coordinator holds its world weakly, so both are returned.
    private func perchLanding(maxHeight: Float?) -> (DragonFlightCoordinator, AnyObject) {
        let (flight, world) = setUp {
            $0.fight = .air
            $0.target = SIMD3(0, 0, 0)
        }
        world.perches = [Self.tower]
        world.treeClips = [Self.tower.reference: Self.towerClips]
        world.maxHeight = maxHeight
        tick(flight, seconds: 8)
        world.candidates[0].fight = .perch
        for _ in 0 ..< 60 * 30 where flight.landingEvents[Self.dragon] == nil {
            flight.tick(deltaTime: 1.0 / 30)
        }
        return (flight, world)
    }

    @Test func aClearWayKeepsTheFirstLandingClip() {
        let (flight, world) = perchLanding(maxHeight: nil)
        #expect(flight.landingEvents[Self.dragon] == "FlyStopPerchTower")
        for _ in 0 ..< 60 * 30 where flight.phase(of: Self.dragon) != .perched {
            step(flight)
        }
        #expect(flight.phase(of: Self.dragon) == .perched)
        withExtendedLifetime(world) {}
    }

    /// The perch clip puts the dragon on the perch, but only the graph's perch state seats it.
    @Test func aPerchLandingWaitsForTheGraphsPerchState() {
        let (flight, world) = perchLanding(maxHeight: nil)
        for _ in 0 ..< 60 * 30 where flight.flights[Self.dragon]?.awaitsPerchState != true {
            flight.tick(deltaTime: 1.0 / 30)
        }
        #expect(flight.phase(of: Self.dragon) == .landing)
        #expect(flight.flights[Self.dragon]?.feet == Self.tower.feet)
        flight.handle(DragonFlightGraphNames.perching, from: Self.dragon)
        #expect(flight.phase(of: Self.dragon) == .perched)
        withExtendedLifetime(world) {}
    }

    /// A roof above the perch blocks every tested clip, so the last comes down untested.
    @Test func aBlockedWayFallsToTheLastLandingClip() {
        let (flight, _) = perchLanding(maxHeight: Self.tower.feet.z + 600)
        #expect(flight.landingEvents[Self.dragon] == "FlyStopHastyVertical")
    }

    /// Under a roof the forward take-off is blocked, so the dragon climbs in place.
    @Test func aBlockedTakeOffClimbsStraightUp() {
        let (flight, world) = setUp {
            $0.fight = .air
            $0.target = SIMD3(0, 0, 0)
        }
        world.takeOffTrees = [DragonFlightGraphNames.takeOffAction: [
            DragonLandingClip(event: "TakeOff", travel: SIMD3(0, 2048, 1024), seconds: 2),
            DragonLandingClip(event: "TakeOff_Vertical", travel: SIMD3(0, 0, 2048), seconds: 2)
        ]]
        world.maxHeight = 5000
        tick(flight, seconds: 2)
        #expect(world.raised.first == "TakeOff_Vertical")
        #expect(flight.phase(of: Self.dragon) == .takingOff)
        let feet = flight.flights[Self.dragon]?.feet ?? .zero
        #expect(simd_length(SIMD2(feet.x, feet.y)) < 1)
        #expect(feet.z > 0)
    }

    /// With nothing in the way the forward take-off is kept.
    @Test func anOpenTakeOffFliesForward() {
        let (flight, world) = setUp {
            $0.fight = .air
            $0.target = SIMD3(0, 0, 0)
        }
        world.takeOffTrees = [DragonFlightGraphNames.takeOffAction: [
            DragonLandingClip(event: "TakeOff", travel: SIMD3(0, 2048, 1024), seconds: 2),
            DragonLandingClip(event: "TakeOff_Vertical", travel: SIMD3(0, 0, 2048), seconds: 2)
        ]]
        tick(flight, seconds: 2)
        #expect(world.raised.first == "TakeOff")
        #expect(flight.flights[Self.dragon]?.takesOffVertically == false)
    }
}
