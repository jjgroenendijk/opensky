// A paired idle starts two graphs: the lead's on the idle's event and the partner's on the
// event with `pa_` toggled, the partner moving to the lead. The pair ends when the first
// synchronized clip stops, or on a timeout.

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyNavigation
import OpenSkyRuntimeState
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
final class PairedIdleWorld: IdleWorld {
    static let master = "Actors\\Character\\Behaviors\\0_Master.hkx"

    var graphFlags: Set<String> = []
    /// The root behavior file of every actor, lowercased.
    var rootBehavior: String? = PairedIdleWorld.master.lowercased()

    func rootBehavior(of _: ReferenceKey) -> String? {
        rootBehavior
    }

    var animationProject: String?

    func animationProject(of _: ReferenceKey) -> String? {
        animationProject
    }

    func idleGraphFlag(_ name: String, on _: ReferenceKey) -> Bool {
        graphFlags.contains(name)
    }

    var takesEvent: Set<ReferenceKey> = []
    var ownGraphs: Set<ReferenceKey> = []
    var raised: [(event: String, actor: ReferenceKey)] = []
    var poses: [ReferenceKey: PairedActorPose] = [:]
    var marks: [ReferenceKey: BehaviorSynchronizedMark] = [:]
    var held: Set<ReferenceKey> = []
    var killCamCancels = 0

    func idleReferencePlacements() -> [IdleReferencePlacement]? {
        nil
    }

    var actors: [IdleActorPresence] = []

    func idleActors() -> [IdleActorPresence] {
        actors
    }

    func idleConditionContext() -> ConditionContext {
        ConditionContext()
    }

    var idleStateSequence: UInt64 {
        0
    }

    /// The idles whose clips still load, and what was asked for or stopped.
    var loadingSets: Set<String> = []
    var preparedFurniture: [String?] = []
    var stoppedIdles: [(actor: ReferenceKey, isInstant: Bool)] = []

    func prepareIdle(_ event: String, isInstantEntry _: Bool, on _: ReferenceKey) -> Bool {
        !loadingSets.contains(event)
    }

    func prepareFurniture(_ event: String?, on _: ReferenceKey) {
        preparedFurniture.append(event)
    }

    func idleStopped(on actor: ReferenceKey, isInstant: Bool) {
        stoppedIdles.append((actor, isInstant))
    }

    func runsOwnGraph(_ actor: ReferenceKey) -> Bool {
        ownGraphs.contains(actor)
    }

    var startingGraphs: Set<ReferenceKey> = []
    var isIdleWorldCovered = false

    func isGraphStarting(_ actor: ReferenceKey) -> Bool {
        startingGraphs.contains(actor)
    }

    var idleAnimationTime: Float? {
        0
    }

    var realSeconds: Double?

    var idleRealSeconds: Double? {
        realSeconds
    }

    struct MarkerWalk {
        let point: SIMD3<Float>
        let heading: Float
        let radius: Float
    }

    private(set) var markerWalks: [MarkerWalk] = []

    func walkActor(
        _: ReferenceKey, to point: SIMD3<Float>, heading: Float, within radius: Float
    ) -> NPCMoveCommandResult {
        markerWalks.append(MarkerWalk(point: point, heading: heading, radius: radius))
        return .started
    }

    func turnActor(_: ReferenceKey, toHeading _: Float, within _: Float) -> Float? {
        nil
    }

    var props: [ReferenceKey: [ActorPropAttachment]] = [:]

    func setProps(_ props: [ActorPropAttachment], on actor: ReferenceKey) {
        self.props[actor] = props
    }

    private(set) var sentEvents: [String] = []

    func idleAnimationEvent(_ name: String, on _: ReferenceKey) {
        sentEvents.append(name)
    }

    func raiseIdleEvent(_ name: String, state _: String?, on actor: ReferenceKey) -> Bool {
        raised.append((name, actor))
        return takesEvent.contains(actor)
    }

    var handles: [ReferenceKey: Bool] = [:]

    func idleEventWouldBeTaken(_: String, on actor: ReferenceKey) -> Bool {
        handles[actor] ?? true
    }

    func pairedActorPose(of actor: ReferenceKey) -> PairedActorPose? {
        poses[actor]
    }

    func placePairedActor(_ actor: ReferenceKey, at pose: PairedActorPose) {
        poses[actor] = pose
    }

    var halves: [String: BehaviorSynchronizedMark] = [:]
    var hasRoom = true
    private(set) var roomTests: [(actor: ReferenceKey, mark: PairedActorPose)] = []

    func pairedHalf(
        onEvent name: String, of _: ReferenceKey
    ) -> BehaviorSynchronizedMark? {
        halves[name]
    }

    func hasRoom(for actor: ReferenceKey, at mark: PairedActorPose) -> Bool {
        roomTests.append((actor, mark))
        return hasRoom
    }

    func synchronizedMark(of actor: ReferenceKey) -> BehaviorSynchronizedMark? {
        marks[actor]
    }

    func holdSynchronizedClips(_ hold: Bool, of actor: ReferenceKey) {
        if hold {
            held.insert(actor)
        } else {
            held.remove(actor)
        }
    }

    private(set) var heldKills: [ReferenceKey] = []

    func killHeldActor(_ actor: ReferenceKey, killer: ReferenceKey?) {
        heldKills.append(actor)
    }

    private(set) var pairedTiltEnds: [ReferenceKey] = []

    func endPairedTilt(of actor: ReferenceKey) {
        pairedTiltEnds.append(actor)
    }

    func cancelKillCam() {
        killCamCancels += 1
    }
}

@MainActor
struct PairedAnimationTests {
    private static let killer = ReferenceKey.plugin(name: "skyrim.esm", objectID: 1)
    private static let victim = ReferenceKey.plugin(name: "skyrim.esm", objectID: 2)

    private static func play(_ event: String = "pa_KillMoveC") -> PairedAnimationPlay {
        PairedAnimationPlay(
            lead: killer, partner: victim, idle: "1HMKillMoveC", event: event, start: 0
        )
    }

    @Test func aPairStartsByItsEventAlone() {
        let world = PairedIdleWorld()
        let idles = IdleCoordinator(world: world, data: nil)
        #expect(!idles.startPair("HorseExit", lead: Self.killer, partner: Self.victim))
        #expect(idles.pairs.isEmpty)
        world.takesEvent = [Self.killer, Self.victim]
        world.raised = []
        #expect(idles.startPair("HorseExit", lead: Self.killer, partner: Self.victim))
        #expect(world.raised.map(\.event) == ["HorseExit", "pa_HorseExit"])
        #expect(idles.pairs.count == 1)
    }

    @Test func eachGraphTakesItsOwnEvent() {
        let world = PairedIdleWorld()
        world.takesEvent = [Self.killer, Self.victim]
        let idles = IdleCoordinator(world: world, data: nil)
        let report = IdleCoordinator.PairedStart(owner: idles).fire(Self.play(), trace: [])
        #expect(report.failure == nil)
        #expect(world.raised.map(\.actor) == [Self.killer, Self.victim])
        #expect(world.raised.map(\.event) == ["pa_KillMoveC", "KillMoveC"])
        #expect(idles.pairedAnimation(of: Self.victim)?.isKillMove == true)
    }

    /// The victim's half leads, so the killer is the one that needs room, at its mark.
    @Test func aPairWithoutRoomSendsNoEvent() throws {
        let world = PairedIdleWorld()
        world.takesEvent = [Self.killer, Self.victim]
        world.poses = [
            Self.killer: PairedActorPose(feet: SIMD3(0, 300, 0), heading: 0),
            Self.victim: PairedActorPose(feet: SIMD3(100, 0, 0), heading: 0)
        ]
        world.halves = [
            "pa_KillMoveC": BehaviorSynchronizedMark(
                getToMarkTime: 0, reorientsSupportCharacter: true
            ),
            "KillMoveC": BehaviorSynchronizedMark(
                getToMarkTime: 0, reorientsSupportCharacter: true, leadsPair: true
            )
        ]
        world.hasRoom = false
        let idles = IdleCoordinator(world: world, data: nil)
        let start = IdleCoordinator.PairedStart(owner: idles)
        #expect(start.fire(Self.play(), trace: []).failure == "no room for the pair")
        #expect(world.raised.isEmpty)
        #expect(idles.pairs.isEmpty)
        let test = try #require(world.roomTests.first)
        #expect(test.actor == Self.killer)
        #expect(test.mark.feet == SIMD3(100, 0, 0))

        world.halves["pa_KillMoveC"]?.movesActor = true
        #expect(start.fire(Self.play(), trace: []).failure == nil, "its clip moves it")
        #expect(world.roomTests.count == 1)
    }

    @Test func thePartnerReachesTheMarkOverTheGetToMarkTime() {
        let world = PairedIdleWorld()
        world.takesEvent = [Self.killer, Self.victim]
        world.poses = [
            Self.killer: PairedActorPose(feet: SIMD3(100, 0, 0), heading: 1),
            Self.victim: PairedActorPose(feet: .zero, heading: 0)
        ]
        let idles = IdleCoordinator(world: world, data: nil)
        IdleCoordinator.PairedStart(owner: idles).fire(Self.play(), trace: [])
        // The partner's graph shows no synchronized clip yet: the partner waits one update.
        idles.approachMarks(now: 0)
        #expect(world.poses[Self.victim]?.feet == .zero)
        world.marks[Self.victim] = BehaviorSynchronizedMark(
            getToMarkTime: 0.5, reorientsSupportCharacter: true
        )
        idles.approachMarks(now: 0.25)
        #expect(world.poses[Self.victim] == PairedActorPose(feet: SIMD3(50, 0, 0), heading: 0.5))
        #expect(idles.pairs.first?.isAtMark == false)
        idles.approachMarks(now: 0.5)
        #expect(world.poses[Self.victim] == PairedActorPose(feet: SIMD3(100, 0, 0), heading: 1))
        #expect(idles.pairs.first?.isAtMark == true)
    }

    @Test func withoutReorientThePartnerStandsOnTheMarkWithItsOwnHeading() {
        let start = PairedActorPose(feet: .zero, heading: 0.3)
        let mark = PairedActorPose(feet: SIMD3(10, 0, 0), heading: 2)
        let rule = BehaviorSynchronizedMark(getToMarkTime: 1, reorientsSupportCharacter: false)
        let pose = PairedAnimationCore.approach(from: start, to: mark, after: 0.1, rule)
        #expect(pose == PairedActorPose(feet: SIMD3(10, 0, 0), heading: 0.3))
        let turn = PairedAnimationCore.approach(
            from: PairedActorPose(feet: .zero, heading: 3),
            to: PairedActorPose(feet: .zero, heading: -3),
            after: 0.5,
            BehaviorSynchronizedMark(getToMarkTime: 1, reorientsSupportCharacter: true)
        )
        // The shorter way from 3 to -3 radians crosses pi, not zero.
        #expect(turn.heading > 3)
    }

    @Test func aLeadThatRefusesTheEventStartsNoPair() {
        let world = PairedIdleWorld()
        world.takesEvent = [Self.victim]
        let idles = IdleCoordinator(world: world, data: nil)
        let report = IdleCoordinator.PairedStart(owner: idles).fire(Self.play(), trace: [])
        #expect(report.seconds == 0)
        #expect(report.failure != nil)
        #expect(world.raised.map(\.actor) == [Self.killer])
        #expect(idles.pairs.isEmpty)
    }

    @Test func theFirstStoppedClipEndsThePairAndEachActorHearsPairEnd() {
        let world = PairedIdleWorld()
        world.takesEvent = [Self.killer, Self.victim]
        let idles = IdleCoordinator(world: world, data: nil)
        IdleCoordinator.PairedStart(owner: idles).fire(Self.play(), trace: [])
        let mark = BehaviorSynchronizedMark(getToMarkTime: 0, reorientsSupportCharacter: true)
        world.marks = [Self.killer: mark, Self.victim: mark]
        idles.endFinishedPairs(now: 1)
        #expect(idles.pairs.first?.synchronizedActors == [Self.killer, Self.victim])
        world.raised = []
        world.marks[Self.victim] = nil
        idles.endFinishedPairs(now: 2)
        #expect(idles.pairs.isEmpty)
        #expect(world.raised.map(\.event) == ["PairEnd", "PairEnd"])
        #expect(world.raised.map(\.actor) == [Self.killer, Self.victim])
        #expect(world.pairedTiltEnds == [Self.killer, Self.victim])
    }

    @Test func aGraphWithoutPairEndGetsPairedStopUnlessSomebodyIsDead() {
        let world = PairedIdleWorld()
        world.takesEvent = [Self.killer]
        let idles = IdleCoordinator(world: world, data: nil)
        IdleCoordinator.PairedStart(owner: idles).fire(Self.play(), trace: [])
        world.raised = []
        idles.finishPair(Self.play(), actors: [:])
        #expect(world.raised.map(\.event) == ["PairEnd", "PairEnd", "PairedStop"])
        world.raised = []
        // A graph that takes the name but has no transition on it gets `PairedStop` at once.
        world.handles[Self.killer] = false
        idles.finishPair(Self.play(), actors: [:])
        #expect(world.raised.map(\.event) == ["PairEnd", "PairedStop", "PairEnd", "PairedStop"])
        #expect(world.raised.map(\.actor) == [Self.killer, Self.killer, Self.victim, Self.victim])
        world.raised = []
        let dead = IdleActorPresence(
            key: Self.victim, feet: .zero, procedure: nil, isDead: true
        )
        idles.finishPair(Self.play(), actors: [Self.victim: dead])
        #expect(world.raised.map(\.event) == ["PairEnd", "PairEnd"])
    }

    @Test func aPairWithoutAStoppedClipHasNoTimeLimit() {
        let world = PairedIdleWorld()
        world.takesEvent = [Self.killer, Self.victim]
        let idles = IdleCoordinator(world: world, data: nil)
        IdleCoordinator.PairedStart(owner: idles).fire(Self.play(), trace: [])
        idles.endFinishedPairs(now: 600)
        #expect(idles.pairs.count == 1)
    }

    @Test func thePartnerTakesTheEventWithPaToggled() {
        #expect(PairedAnimationCore.partnerEvent(of: "pa_VampireFeedStanding_Front")
            == "VampireFeedStanding_Front")
        #expect(PairedAnimationCore.partnerEvent(of: "HorseEnter") == "pa_HorseEnter")
    }

    @Test func onlyPaEventsArePairedAndOnlyKillMovesAreKillMoves() {
        #expect(PairedAnimationCore.isPaired(event: "pa_VampireFeedStanding_Front"))
        #expect(!PairedAnimationCore.isPaired(event: "IdleCannibalFeedStanding"))
        #expect(!Self.play("pa_VampireFeedStanding_Front").isKillMove)
        #expect(Self.play("PA_KILLMOVE2HMSLASH").isKillMove)
    }

    private static func startedPair(
        killer: PairedActorPose, victim: PairedActorPose, play: PairedAnimationPlay = play()
    ) -> (PairedIdleWorld, IdleCoordinator) {
        let world = PairedIdleWorld()
        world.takesEvent = [play.lead, play.partner]
        world.poses = [play.lead: killer, play.partner: victim]
        let idles = IdleCoordinator(world: world, data: nil)
        IdleCoordinator.PairedStart(owner: idles).fire(play, trace: [])
        return (world, idles)
    }

    @Test func bothClipsHoldUntilThePartnerStandsOnTheMark() {
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: SIMD3(100, 0, 0), heading: 0),
            victim: PairedActorPose(feet: .zero, heading: 0)
        )
        #expect(world.held == [Self.killer, Self.victim])
        let rule = BehaviorSynchronizedMark(getToMarkTime: 0.3, reorientsSupportCharacter: true)
        world.marks = [Self.killer: rule, Self.victim: rule]
        idles.approachMarks(now: 0.1)
        #expect(world.held == [Self.killer, Self.victim])
        idles.approachMarks(now: 0.3)
        #expect(idles.pairs.first?.isAtMark == true)
        #expect(world.held.isEmpty)
    }

    @Test func aPartnerAlreadyWithinTheThresholdIsInPlaceAtOnce() {
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: SIMD3(0.05, 0, 0), heading: 0),
            victim: PairedActorPose(feet: .zero, heading: 0)
        )
        let rule = BehaviorSynchronizedMark(getToMarkTime: 1, reorientsSupportCharacter: true)
        world.marks = [Self.killer: rule, Self.victim: rule]
        idles.approachMarks(now: 0.01)
        #expect(idles.pairs.first?.isAtMark == true)
    }

    @Test func withoutReorientThePartnerWaitsOutTheGetToMarkTime() {
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: SIMD3(10, 0, 0), heading: 2),
            victim: PairedActorPose(feet: .zero, heading: 0.3)
        )
        let rule = BehaviorSynchronizedMark(getToMarkTime: 0.5, reorientsSupportCharacter: false)
        world.marks = [Self.killer: rule, Self.victim: rule]
        idles.approachMarks(now: 0.1)
        #expect(world.poses[Self.victim] == PairedActorPose(feet: SIMD3(10, 0, 0), heading: 0.3))
        #expect(idles.pairs.first?.isAtMark == false)
        idles.approachMarks(now: 0.5)
        #expect(idles.pairs.first?.isAtMark == true)
    }

    @Test func after3SecondsThePairCountsAsAtItsMarks() {
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: SIMD3(100, 0, 0), heading: 0),
            victim: PairedActorPose(feet: .zero, heading: 0)
        )
        let rule = BehaviorSynchronizedMark(getToMarkTime: 10, reorientsSupportCharacter: true)
        world.marks = [Self.killer: rule, Self.victim: rule]
        idles.approachMarks(now: 2.9)
        #expect(idles.pairs.first?.isAtMark == false)
        idles.approachMarks(now: 3)
        #expect(idles.pairs.first?.isAtMark == true)
    }
}

extension PairedAnimationTests {
    /// The 3 s run on the real-time clock from the last joiner, so a menu that stops the
    /// game clock uses them up.
    @Test func theMarkWaitRunsOnTheRealTimeClock() {
        let world = PairedIdleWorld()
        world.realSeconds = 100
        world.takesEvent = [Self.killer, Self.victim]
        world.poses = [
            Self.killer: PairedActorPose(feet: SIMD3(100, 0, 0), heading: 0),
            Self.victim: PairedActorPose(feet: .zero, heading: 0)
        ]
        let rule = BehaviorSynchronizedMark(getToMarkTime: 10, reorientsSupportCharacter: true)
        world.marks = [Self.killer: rule, Self.victim: rule]
        let idles = IdleCoordinator(world: world, data: nil)
        IdleCoordinator.PairedStart(owner: idles).fire(Self.play(), trace: [])
        world.realSeconds = 102.9
        idles.approachMarks(now: 0)
        #expect(idles.pairs.first?.isAtMark == false)
        world.realSeconds = 103
        idles.approachMarks(now: 0)
        #expect(idles.pairs.first?.isAtMark == true)
    }

    @Test func aPartnerWithTheOnlyLeadFlagLeadsAndTheStarterMoves() {
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: .zero, heading: 0),
            victim: PairedActorPose(feet: SIMD3(20, 0, 0), heading: 1)
        )
        world.marks = [
            Self.killer: BehaviorSynchronizedMark(
                getToMarkTime: 0,
                reorientsSupportCharacter: true
            ),
            Self.victim: BehaviorSynchronizedMark(
                getToMarkTime: 0, reorientsSupportCharacter: true, leadsPair: true
            )
        ]
        idles.approachMarks(now: 0.1)
        #expect(idles.pairs.first?.mover == Self.killer)
        #expect(world.poses[Self.killer] == PairedActorPose(feet: SIMD3(20, 0, 0), heading: 1))
        #expect(world.poses[Self.victim] == PairedActorPose(feet: SIMD3(20, 0, 0), heading: 1))
    }
}

extension PairedAnimationTests {
    /// The victim leads. Its half starts 121 units ahead of the origin and faces back, so the
    /// killer stands 121 units in front of it.
    @Test func eachHalfStartsWhereItsParentTrackPutsIt() {
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: .zero, heading: 0),
            victim: PairedActorPose(feet: SIMD3(0, 100, 7), heading: 0)
        )
        var victim = BehaviorSynchronizedMark(
            getToMarkTime: 0, reorientsSupportCharacter: true, leadsPair: true
        )
        victim.start = HKABonePose(
            translation: SIMD3(0, 121, 0), rotation: simd_quatf(angle: .pi, axis: SIMD3(0, 0, 1)),
            scale: SIMD3(1, 1, 1)
        )
        var killer = BehaviorSynchronizedMark(getToMarkTime: 0, reorientsSupportCharacter: true)
        killer.isReady = false
        world.marks = [Self.killer: killer, Self.victim: victim]
        idles.approachMarks(now: 0.1)
        #expect(world.poses[Self.killer]?.feet == .zero, "its clip still loads")

        killer.isReady = true
        world.marks[Self.killer] = killer
        idles.approachMarks(now: 0.2)
        let place = world.poses[Self.killer] ?? PairedActorPose(feet: .zero, heading: 0)
        #expect(simd_distance(place.feet, SIMD3(0, 221, 0)) < 0.01)
        #expect(abs(abs(place.heading) - .pi) < 0.001)
        #expect(idles.pairs.first?.isAtMark == true)
    }

    @Test func onlyAClipThatMovesItsActorCarriesIt() {
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: .zero, heading: 0),
            victim: PairedActorPose(feet: .zero, heading: 0)
        )
        var clip = BehaviorSynchronizedMark(getToMarkTime: 0, reorientsSupportCharacter: true)
        world.marks = [Self.killer: clip, Self.victim: clip]
        idles.approachMarks(now: 0.1)
        clip.root = HKABonePose(
            translation: SIMD3(0, 30, 5), rotation: simd_quatf(angle: 0, axis: SIMD3(0, 0, 1)),
            scale: SIMD3(1, 1, 1)
        )
        world.marks[Self.killer] = clip
        clip.movesActor = true
        world.marks[Self.victim] = clip
        idles.approachMarks(now: 0.2)
        idles.approachMarks(now: 0.3)
        #expect(world.poses[Self.killer]?.feet == .zero)
        #expect(world.poses[Self.victim]?.feet == SIMD3(0, 30, 0), "the ground keeps its height")
    }

    @Test func aRiderAndItsMountAreNotPlacedByThePair() {
        let world = PairedIdleWorld()
        world.takesEvent = [Self.killer, Self.victim]
        world.poses = [
            Self.killer: PairedActorPose(feet: SIMD3(0, 0, 130), heading: 0),
            Self.victim: PairedActorPose(feet: .zero, heading: 0)
        ]
        let idles = IdleCoordinator(world: world, data: nil)
        #expect(idles.startPair("HorseExit", lead: Self.killer, partner: Self.victim))
        idles.approachMarks(now: 0)
        #expect(idles.pairs.first?.isAtMark == true)
        #expect(world.held.isEmpty)
        idles.approachMarks(now: 0.1)
        #expect(world.poses[Self.killer]?.feet == SIMD3(0, 0, 130))
    }

    @Test func thePlayerTakesTheMarksHeadingAtOnce() {
        let play = PairedAnimationPlay(
            lead: Self.killer, partner: .player, idle: "Feed", event: "pa_Feed", start: 0
        )
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: SIMD3(100, 0, 0), heading: 1.5),
            victim: PairedActorPose(feet: .zero, heading: 0), play: play
        )
        let rule = BehaviorSynchronizedMark(getToMarkTime: 1, reorientsSupportCharacter: false)
        world.marks = [Self.killer: rule, .player: rule]
        idles.approachMarks(now: 0.1)
        #expect(world.poses[.player]?.heading == 1.5)
    }
}

extension PairedAnimationTests {
    @Test func aClipThatStopsEarlyWithThePlayerCancelsTheKillCam() {
        let play = PairedAnimationPlay(
            lead: .player, partner: Self.victim, idle: "KillMove", event: "pa_KillMoveC", start: 0
        )
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: .zero, heading: 0),
            victim: PairedActorPose(feet: .zero, heading: 0), play: play
        )
        world.marks = [
            .player: BehaviorSynchronizedMark(
                getToMarkTime: 0, reorientsSupportCharacter: true, clipProgress: 0.13
            ),
            Self.victim: BehaviorSynchronizedMark(getToMarkTime: 0, reorientsSupportCharacter: true)
        ]
        idles.endFinishedPairs(now: 0.4)
        world.marks[.player] = nil
        idles.endFinishedPairs(now: 0.5)
        #expect(idles.pairs.isEmpty)
        #expect(world.killCamCancels == 1)
    }

    @Test func aClipThatStopsLateLeavesTheKillCam() {
        let play = PairedAnimationPlay(
            lead: .player, partner: Self.victim, idle: "KillMove", event: "pa_KillMoveC", start: 0
        )
        let (world, idles) = Self.startedPair(
            killer: PairedActorPose(feet: .zero, heading: 0),
            victim: PairedActorPose(feet: .zero, heading: 0), play: play
        )
        world.marks = [.player: BehaviorSynchronizedMark(
            getToMarkTime: 0, reorientsSupportCharacter: true, clipProgress: 0.5
        )]
        idles.endFinishedPairs(now: 1.5)
        world.marks = [:]
        idles.endFinishedPairs(now: 1.6)
        #expect(world.killCamCancels == 0)
    }
}
