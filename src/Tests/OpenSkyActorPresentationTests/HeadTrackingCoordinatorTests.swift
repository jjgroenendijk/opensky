// The head tracking coordinator: which target each actor's head turns to, the hand-over
// to the default target, the script switch, and the look along a path.
// See docs/skyrim/animation/head-tracking.md.

@testable import OpenSkyActorPresentation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class LookWorld: HeadTrackingWorld {
    var headTrackingSubjects: [HeadTrackingSubject] = []
    var heads: [ReferenceKey: SIMD3<Float>] = [:]
    var script = HeadScriptLook.none
    var path: HeadPathAhead?

    func headPosition(of key: ReferenceKey) -> SIMD3<Float>? {
        heads[key]
    }

    func scriptLook(of _: ReferenceKey) -> HeadScriptLook {
        script
    }

    func pathAhead(of _: ReferenceKey) -> HeadPathAhead? {
        path
    }
}

@MainActor
private final class PlainWorld: HeadTrackingWorld {
    var headTrackingSubjects: [HeadTrackingSubject] = []

    func headPosition(of _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }
}

@MainActor
struct HeadTrackingCoordinatorTests {
    private static let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x600)
    private static let other = ReferenceKey.plugin(name: "test.esm", objectID: 0x601)
    private static let beside = SIMD3<Float>(200, 200, 120)

    private let world = LookWorld()
    private let tracking: HeadTrackingCoordinator

    init() throws {
        tracking = HeadTrackingCoordinator(world: world)
        try setSubject(tracksPath: false)
    }

    private func setSubject(tracksPath: Bool) throws {
        let clip = try BehaviorFixture.splineClip(boneIndex: 0)
        let playback = ActorAnimationPlayback(
            actor: FormID(0x600),
            clip: ActorAnimationClip(
                skeleton: BehaviorProjectFixture.rig, animation: clip.animation,
                binding: clip.binding
            ),
            models: []
        )
        world.headTrackingSubjects = [HeadTrackingSubject(
            key: Self.actor, playback: playback, worldFromActor: matrix_identity_float4x4,
            tracksPath: tracksPath
        )]
    }

    private func run(seconds: Float) {
        for _ in 0 ..< Int(seconds * 60) {
            tracking.tick(deltaTime: 1.0 / 60)
        }
    }

    private var turned: Bool {
        guard let look = tracking.looks[Self.actor] else { return false }
        return abs(look.yaw) > 0.05 || abs(look.pitch) > 0.05
    }

    /// The social pass picks the default target; nearness alone turns no head.
    @Test func anActorLooksAtTheDefaultTargetTheSocialPassPicked() {
        world.heads[.player] = Self.beside
        run(seconds: 2)
        #expect(!turned)
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        run(seconds: 2)
        #expect(turned)
        #expect(world.headTrackingSubjects[0].playback.headLook == tracking.looks[Self.actor])
        tracking.isEnabled = false
        #expect(world.headTrackingSubjects[0].playback.headLook == .forward)
    }

    @Test func aScriptTargetIsLookedAtAndStaysTheDefaultWhenCleared() {
        world.heads[Self.other] = Self.beside
        world.script = HeadScriptLook(target: Self.other)
        run(seconds: 2)
        #expect(turned)
        #expect(tracking.scriptTimers[Self.actor] != nil)
        world.script = .none
        run(seconds: 2)
        #expect(turned, "the cleared target is held for fAIHoldDefaultHeadTrackTimer")
        #expect(tracking.scriptTimers[Self.actor] == nil)
        run(seconds: tracking.settings.holdDefault + 2)
        #expect(!turned)
    }

    @Test func aWorldWithoutScriptsOrPathsGivesNeither() {
        let plain = PlainWorld()
        #expect(plain.scriptLook(of: Self.actor) == .none)
        #expect(plain.pathAhead(of: Self.actor) == nil)
    }

    @Test func aScriptSwitchedOffHeadLooksAhead() {
        world.heads[.player] = Self.beside
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        world.script = HeadScriptLook(isOff: true)
        run(seconds: 2)
        #expect(!turned)
    }

    @Test func aDialogueTargetThatEndsIsHeldAsTheDefault() {
        world.heads[Self.other] = Self.beside
        tracking.setLookTarget(Self.other, for: Self.actor, dialogue: true)
        run(seconds: 2)
        #expect(turned)
        tracking.setLookTarget(nil, for: Self.actor)
        run(seconds: 2)
        #expect(turned)
        run(seconds: tracking.settings.holdDefault + 2)
        #expect(!turned)
    }

    @Test func aTimedTargetLetsGoOnItsOwn() {
        world.heads[Self.other] = Self.beside
        tracking.setLookTarget(Self.other, for: Self.actor, seconds: 1)
        run(seconds: 0.9)
        #expect(turned)
        run(seconds: 3)
        #expect(!turned)
    }

    /// Nothing takes the eye off a stranger the actor warns, dialogue included.
    @Test func aWarnedStrangerBeatsEveryOtherTarget() throws {
        world.heads[Self.other] = Self.beside
        world.heads[.player] = SIMD3(-200, 200, 120)
        tracking.setWarningLookTarget(Self.other, for: Self.actor, seconds: nil)
        run(seconds: 2)
        let side = try #require(tracking.looks[Self.actor]).yaw.sign
        #expect(turned)
        tracking.setLookTarget(.player, for: Self.actor, dialogue: true)
        world.script = HeadScriptLook(target: .player)
        run(seconds: 4)
        #expect(tracking.looks[Self.actor]?.yaw.sign == side)

        tracking.setWarningLookTarget(Self.other, for: Self.actor, seconds: 5)
        run(seconds: 2)
        #expect(tracking.looks[Self.actor]?.yaw.sign != side, "any other target wins at once")
    }

    @Test func aStrangerThatLeftIsHeldForItsTimeOnly() {
        world.heads[Self.other] = Self.beside
        tracking.setWarningLookTarget(Self.other, for: Self.actor, seconds: nil)
        run(seconds: 2)
        tracking.setWarningLookTarget(Self.other, for: Self.actor, seconds: 5)
        run(seconds: 4.5)
        #expect(turned)
        run(seconds: 3)
        #expect(!turned)
    }

    /// Only a race with graph head tracking reports a target its head cannot reach.
    @Test func aTargetPastTheReachIsOutOfRangeForAGraphTrackedHead() throws {
        func isOut(_ degrees: Float, before: Bool = false, of actor: ReferenceKey) -> Bool {
            tracking.isLookOutOfRange(angle: degrees * .pi / 180, before: before, for: actor)
        }
        #expect(!isOut(120, of: Self.actor))
        try setSubject(tracksPath: true)
        #expect(isOut(96, of: Self.actor))
        #expect(!isOut(94, of: Self.actor))
        #expect(isOut(86, before: true, of: Self.actor), "the last state stays down to 85")
        #expect(!isOut(84, before: true, of: Self.actor))
        #expect(!isOut(120, of: Self.other))
        world.script = HeadScriptLook(isOff: true)
        #expect(!isOut(120, of: Self.actor))
        world.script = .none
        tracking.setHeadTracking(false, for: Self.actor)
        #expect(!isOut(120, of: Self.actor))
        tracking.setHeadTracking(true, for: Self.actor)
        tracking.isEnabled = false
        #expect(!isOut(120, of: Self.actor))
    }

    @Test func onlyADialogueTargetThatIsThePlayerCountsAsTalk() {
        #expect(!tracking.talksWithPlayer(Self.actor))
        tracking.setLookTarget(.player, for: Self.actor, dialogue: true)
        #expect(tracking.talksWithPlayer(Self.actor))
        tracking.setLookTarget(.player, for: Self.actor)
        #expect(!tracking.talksWithPlayer(Self.actor))
        tracking.setLookTarget(Self.other, for: Self.actor, dialogue: true)
        #expect(!tracking.talksWithPlayer(Self.actor))
    }

    @Test func theHeadTurnIsTheLookOnTopOfTheClip() {
        #expect(tracking.headTurn(of: Self.actor) == 0)
        world.heads[.player] = Self.beside
        tracking.setDefaultLookTarget(.player, for: Self.actor)
        run(seconds: 2)
        #expect(tracking.headTurn(of: Self.actor) < -0.5, "the target is on its right")
    }

    @Test func onlyAPathTrackingActorLooksAlongItsPath() throws {
        world.path = HeadPathAhead(speed: 100, points: [.zero, SIMD3(150, 150, 0)])
        run(seconds: 2)
        #expect(!turned)
        try setSubject(tracksPath: true)
        run(seconds: 2)
        #expect(turned)
        tracking.setHeadTracking(false, for: Self.actor)
        run(seconds: 2)
        #expect(!turned, "HeadTrackingOff holds the head forward")
    }
}
