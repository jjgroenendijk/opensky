// The head tracking coordinator: the point each actor's graph gets, the look slots over
// time, and the body turn. See docs/skyrim/animation/head-tracking.md and body-turn.md.

@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class LookWorld: HeadTrackingWorld {
    var headTrackingSubjects: [HeadTrackingSubject] = []
    var heads: [ReferenceKey: SIMD3<Float>] = [:]
    var doors: Set<ReferenceKey> = []
    var path: HeadPathAhead?
    var outOfReach = false
    var facts = BodyTurnFacts()
    /// The radians each turn of a body leaves; the last one repeats.
    var turnsLeft: [Float?] = [1]
    private(set) var points: [SIMD3<Float>?] = []
    private(set) var droppedScriptLooks: [ReferenceKey] = []
    private(set) var droppedBodyLooks: [ReferenceKey] = []
    private(set) var turnedToward: [SIMD3<Float>] = []
    private(set) var released: [ReferenceKey] = []

    func headPosition(of key: ReferenceKey) -> SIMD3<Float>? {
        heads[key]
    }

    func isDoor(_ key: ReferenceKey) -> Bool {
        doors.contains(key)
    }

    func pathAhead(of _: ReferenceKey) -> HeadPathAhead? {
        path
    }

    func dropScriptLook(of key: ReferenceKey) {
        droppedScriptLooks.append(key)
    }

    func dropBodyLook(of key: ReferenceKey) {
        droppedBodyLooks.append(key)
    }

    func steerHead(of _: ReferenceKey, toward point: SIMD3<Float>?) {
        points.append(point)
    }

    func isLookOutOfReach(of _: ReferenceKey) -> Bool {
        outOfReach
    }

    func bodyTurnFacts(of _: ReferenceKey) -> BodyTurnFacts {
        facts
    }

    func turnBody(of _: ReferenceKey, toward point: SIMD3<Float>, within _: Float) -> Float? {
        turnedToward.append(point)
        return turnsLeft.count > 1 ? turnsLeft.removeFirst() : turnsLeft[0]
    }

    func releaseBody(of key: ReferenceKey) {
        released.append(key)
    }
}

@MainActor
struct HeadTrackingCoordinatorTests {
    private static let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x600)
    private static let other = ReferenceKey.plugin(name: "test.esm", objectID: 0x601)
    private static let beside = SIMD3<Float>(200, 200, 120)
    private static let playerHead = SIMD3<Float>(-200, 200, 120)

    private let world = LookWorld()
    private let tracking: HeadTrackingCoordinator

    init() {
        tracking = HeadTrackingCoordinator(world: world)
        world.heads = [Self.other: Self.beside, .player: Self.playerHead]
        setSubject()
    }

    private func setSubject(_ look: HeadLookFacts = .none, usesGraph: Bool = true) {
        world.headTrackingSubjects = [HeadTrackingSubject(
            key: Self.actor, feet: .zero, eye: SIMD3(0, 0, 120), usesGraph: usesGraph, look: look
        )]
    }

    /// The point one frame gives the graph.
    @discardableResult
    private func tick(_ deltaTime: Float = 0.1) -> SIMD3<Float>? {
        tracking.tick(deltaTime: deltaTime)
        return world.points.last.flatMap(\.self)
    }

    // MARK: - The head

    /// The social pass picks the default target; nearness alone turns no head.
    @Test func anActorLooksAtTheDefaultTargetTheSocialPassPicked() {
        #expect(tick() == nil)
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        #expect(tick() == Self.playerHead)
        #expect(tracking.defaultLookTarget(of: Self.actor) == .player)
        #expect(tracking.lookTarget(of: Self.actor)?.slot == nil)
        #expect(tracking.hasLookTarget(Self.actor))
        #expect(!tracking.hasLookTarget(Self.other))
        tracking.isEnabled = false
        #expect(!tracking.hasLookTarget(Self.actor))
        #expect(world.points.last == .some(nil), "the head goes back when the setting goes off")
    }

    @Test func aScriptTargetIsLookedAtAndIsHeldWhenCleared() {
        setSubject(HeadLookFacts(targets: [.script: Self.other]))
        #expect(tick() == Self.beside)
        #expect(tracking.lookTarget(of: Self.actor)?.slot == .script)
        setSubject()
        #expect(tick() == Self.beside, "it stays the default target")
        #expect(!tracking.picksDefaultTarget(Self.actor))
        tick(tracking.settings.holdDefault + 0.1)
        #expect(tracking.picksDefaultTarget(Self.actor))
    }

    @Test func anActorThatIsSwitchedOffLooksAhead() {
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        setSubject(HeadLookFacts(isOff: true))
        #expect(tick() == nil)
        setSubject()
        tracking.setHeadTracking(false, for: Self.actor)
        #expect(tick() == nil, "HeadTrackingOff holds the head forward")
        tracking.setHeadTracking(true, for: Self.actor)
        #expect(tick() == Self.playerHead)
    }

    @Test func aDoorOrTheActorItselfIsNoTarget() {
        world.heads[Self.actor] = SIMD3(0, 0, 120)
        tracking.setDefaultLookTarget(Self.actor, for: Self.actor)
        #expect(tick() == nil)
        world.doors = [Self.other]
        tracking.setDefaultLookTarget(Self.other, for: Self.actor)
        #expect(tick() == nil)
    }

    @Test func anActorWithNoTargetLooksAlongItsPath() {
        world.path = HeadPathAhead(points: [.zero, SIMD3(0, 1000, 0)])
        #expect(tick() == SIMD3(0, 160, 120), "the look point is at the height of its eyes")
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        #expect(tick() == Self.playerHead)
    }

    /// `bDisableHeadTracking` leaves the look along the path.
    @Test func theDisabledSettingIgnoresTargetsButNotThePath() {
        var settings = HeadTrackingSettings.vanilla
        settings.ini.isDisabled = true
        let tracking = HeadTrackingCoordinator(world: world, tracking: settings)
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        world.path = HeadPathAhead(points: [.zero, SIMD3(0, 1000, 0)])
        world.outOfReach = true
        tracking.tick(deltaTime: 0.1)
        #expect(world.points == [SIMD3(0, 160, 120)])
        #expect(!tracking.isLookOutOfRange(for: Self.actor))
    }

    @Test func aRaceWithoutGraphHeadTrackingGetsNoPoint() {
        setSubject(usesGraph: false)
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        world.outOfReach = true
        tick()
        #expect(world.points.isEmpty)
        #expect(world.turnedToward.isEmpty)
    }

    @Test func aGlanceMovesTheLookPoint() {
        var settings = HeadTrackingSettings.vanilla
        settings.idle.offsetMin = 10
        settings.idle.offsetMax = 10
        let tracking = HeadTrackingCoordinator(world: world, tracking: settings)
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        for _ in 0 ..< 40 {
            tracking.tick(deltaTime: 0.1)
        }
        let points = world.points.compactMap(\.self)
        #expect(points.contains(Self.playerHead))
        #expect(points.contains { simd_distance($0, Self.playerHead) > 10 })
    }

    @Test func onlyADialogueTargetThatIsThePlayerCountsAsTalk() {
        #expect(!tracking.talksWithPlayer(Self.actor))
        tracking.setLook(.player, in: .dialogue, for: Self.actor, seconds: nil)
        #expect(tracking.talksWithPlayer(Self.actor))
        #expect(tracking.takeEndedTalks().isEmpty)
        tracking.clearLook(.dialogue, for: Self.actor)
        #expect(!tracking.talksWithPlayer(Self.actor))
        #expect(tracking.takeEndedTalks() == [Self.actor])
        #expect(tracking.takeEndedTalks().isEmpty)
        tracking.setLook(Self.other, in: .dialogue, for: Self.actor, seconds: nil)
        #expect(!tracking.talksWithPlayer(Self.actor))
    }

    @Test func aSceneThatBeginsOrEndsDropsTheScriptTarget() {
        setSubject(HeadLookFacts(targets: [.script: Self.other], isInScene: true))
        #expect(tick() == nil)
        #expect(world.droppedScriptLooks == [Self.actor])
        #expect(tick() == Self.beside, "a target set in the scene counts")
        #expect(world.droppedScriptLooks.count == 1)
    }

    @Test func anActorThatLeftForgetsItsSlots() {
        tracking.setLook(.player, in: .dialogue, for: Self.actor, seconds: nil)
        setSubject(HeadLookFacts(bodyTarget: Self.other))
        tick()
        #expect(tracking.holdsBody(Self.actor))
        world.headTrackingSubjects = []
        tick()
        #expect(tracking.lookTarget(of: Self.actor) == nil)
        #expect(!tracking.holdsBody(Self.actor))
        #expect(world.droppedBodyLooks == [Self.actor])
    }

    // MARK: - The body

    @Test func theBodyTurnsOnceTheHeadCannotReachAndStopsWithinFiveDegrees() {
        tracking.setLook(.player, in: .dialogue, for: Self.actor, seconds: nil)
        tick()
        #expect(world.turnedToward.isEmpty)
        world.outOfReach = true
        #expect(tracking.isLookOutOfRange(for: Self.actor))
        tick()
        #expect(world.turnedToward == [Self.playerHead])
        world.outOfReach = false
        world.turnsLeft = [0.05]
        tick()
        tick()
        #expect(world.turnedToward.count == 2, "a turn goes on until it faces the target")
        #expect(world.released.isEmpty)
    }

    @Test func aBodyThatMayNotTurnAnyMoreIsLetGo() {
        world.outOfReach = true
        tracking.setLook(.player, in: .dialogue, for: Self.actor, seconds: nil)
        tick()
        world.facts.isBusy = true
        tick()
        tick()
        #expect(world.released == [Self.actor])
        #expect(world.turnedToward.count == 1)
    }

    /// The default target never turns the body.
    @Test func onlyASlotTurnsTheBody() {
        world.outOfReach = true
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        tick()
        #expect(world.turnedToward.isEmpty)
        #expect(!tracking.bodyMayTurn(Self.actor, to: .player))
        tracking.setLook(.player, in: .actor, for: Self.actor, seconds: nil)
        #expect(tracking.bodyMayTurn(Self.actor, to: .player))
        #expect(!tracking.bodyMayTurn(.player, to: Self.actor))
    }

    /// In a scene the action of the line decides, unless the actor talks with the player.
    @Test func aSceneTurnsTheBodyOnlyWhenItsActionSaysSo() {
        setSubject(HeadLookFacts(isInScene: true))
        tick()
        tracking.setLook(Self.other, in: .script, for: Self.actor, seconds: nil)
        #expect(!tracking.bodyMayTurn(Self.actor, to: Self.other))
        tracking.setSceneFacing(true, for: Self.actor)
        #expect(tracking.bodyMayTurn(Self.actor, to: Self.other))
        tracking.setSceneFacing(false, for: Self.actor)
        tracking.setLook(.player, in: .dialogue, for: Self.actor, seconds: nil)
        #expect(tracking.bodyMayTurn(Self.actor, to: .player))
        #expect(!tracking.bodyMayTurn(Self.actor, to: Self.other))
    }

    /// `SetLookAt` with pathing turns the body whatever the head can reach.
    @Test func aLookWithPathingHoldsTheBody() {
        setSubject(HeadLookFacts(bodyTarget: Self.other))
        tick()
        #expect(world.turnedToward == [Self.beside])
        #expect(tracking.holdsBody(Self.actor))
        world.facts.isStuck = true
        tick()
        #expect(world.turnedToward.count == 1)
        setSubject()
        tick()
        #expect(world.released == [Self.actor])
        #expect(!tracking.holdsBody(Self.actor))
    }
}
