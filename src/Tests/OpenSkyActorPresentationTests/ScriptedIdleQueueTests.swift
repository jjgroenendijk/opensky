// A script's idle waits beside a pending instant furniture entry, and one asked for before
// the actor's graph runs is lost (docs/skyrim/animation/idle-runtime.md#papyrus-playidle).

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyRendering
import OpenSkyWorldInterface
import Testing

@MainActor
struct ScriptedIdleQueueTests {
    private static let dragon = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x32DB7)
    private static let perch = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x6CF54)
    private static let bite = ResolvedFormID(plugin: "Base.esm", objectID: 0x11)
    private static let roar = ResolvedFormID(plugin: "Base.esm", objectID: 0x12)

    /// The coordinator holds its world weakly.
    private let world: PairedIdleWorld
    private let idles: IdleCoordinator

    init() throws {
        world = PairedIdleWorld()
        world.actors = [IdleActorPresence(
            key: Self.dragon, feet: .zero, procedure: nil, isDead: false
        )]
        var records = [ESMFixture.recordBytes("AACT", formID: 0x08, fields: [
            ("EDID", ESMFixture.zstring("ActionActivate"))
        ])]
        records += [
            (UInt32(0x10), "EnterPerch", UInt32(0x08)), (0x13, "Attacks", 0),
            (0x11, "Bite", 0x13), (0x12, "Roar", 0x13)
        ].map { formID, name, parent in
            ESMFixture.recordBytes("IDLE", formID: formID, fields: [
                ("EDID", ESMFixture.zstring(name)), ("ENAM", ESMFixture.zstring(name)),
                ("DNAM", ESMFixture.zstring(PairedIdleWorld.master)),
                ("ANAM", ESMFixture.u32(parent, 0)),
                ("DATA", ESMFixture.u8(0, 0, 1, 0) + ESMFixture.u16(0))
            ])
        }
        let store = try IdleStore(plugins: [("Base.esm", ESMFixture.plugin(records: records))])
        idles = IdleCoordinator(world: world, data: IdleSessionData(
            store: store, files: InMemoryFileSource(),
            clips: ActorClipLoader(worker: ImmediateAssetLoadWorker { _ in try Self.clip() }),
            conditionFunctions: .empty,
            planWorker: ImmediateAssetLoadWorker { _ in
                IdlePlaybackPlan(
                    event: "EnterPerch", path: .namedClip, clipPath: "enter.hkx", prop: .none
                )
            }
        ))
    }

    nonisolated private static func clip() throws -> ActorAnimationClip {
        let spline = try BehaviorFixture.splineClip(boneIndex: 0)
        return ActorAnimationClip(
            skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
            binding: spline.binding
        )
    }

    private func enter() {
        #expect(idles.enterFurnitureInstantly(Self.dragon, use: FurnitureUse(
            sitState: .loading, animationType: 0, entry: 0, furniture: Self.perch
        )))
        idles.drainLoads()
        idles.advance()
    }

    private func play(_ idle: ResolvedFormID) -> ScriptedIdleRefusal? {
        idles.playScriptedIdle(idle, on: Self.dragon, target: nil, isKnockedDown: false)
    }

    private func entry(end: Float, throughGraph: Bool = false) throws -> IdleCoordinator.Playing {
        var playing = try IdleCoordinator.Playing(
            clip: Self.clip(), start: 0, end: end, graphEvent: "EnterPerch"
        )
        playing.source = IdleCoordinator.instantSource
        playing.throughGraph = throughGraph
        return playing
    }

    @Test func aScriptedIdleBeforeTheGraphRunsIsLost() {
        world.startingGraphs = [Self.dragon]
        #expect(play(Self.bite) == .noGraph)
        #expect(idles.sessions[Self.dragon] == nil)
    }

    /// The entry's clips are ready, but its event has no graph to go to yet.
    @Test func anEntryWaitsUntilTheGraphRuns() {
        world.startingGraphs = [Self.dragon]
        enter()
        #expect(idles.furnitureUses[Self.dragon]?.sitState == .sitting)
        #expect(idles.sessions[Self.dragon]?.waiting?.source == "instant")
        world.startingGraphs = []
        idles.advance()
        #expect(idles.sessions[Self.dragon]?.waiting == nil)
    }

    @Test func aScriptedIdleWaitsBesideTheEntryAndANewerOneReplacesIt() {
        world.startingGraphs = [Self.dragon]
        enter()
        world.startingGraphs = []
        #expect(play(Self.roar) == nil)
        #expect(play(Self.bite) == nil)
        #expect(idles.sessions[Self.dragon]?.waiting?.source == "instant")
        #expect(idles.sessions[Self.dragon]?.scripted?.idle == Self.bite)
    }

    /// The entry's event goes out first, and the script's idle one frame later.
    @Test func theScriptedIdleFollowsTheEntryByOneFrame() throws {
        world.ownGraphs = [Self.dragon]
        world.takesEvent = [Self.dragon]
        idles.sessions[Self.dragon] = try IdleCoordinator.Session(playing: entry(end: .infinity))
        #expect(play(Self.bite) == nil)
        idles.advance()
        #expect(world.raised.map(\.event) == ["EnterPerch"])
        #expect(idles.sessions[Self.dragon]?.scripted != nil)
        idles.advance()
        #expect(idles.sessions[Self.dragon]?.scripted == nil)
        #expect(idles.reports[Self.dragon]?.chosen == "Bite")
    }

    /// A cut head or a new look builds the body again in the middle of its idle.
    @Test func aRebuiltBodyGoesOnWithItsIdleInTheSameFrame() throws {
        let clip = try Self.clip()
        let old = try ActorAnimationPlayback(actor: FormID(1), clip: Self.clip(), models: [])
        let new = try ActorAnimationPlayback(actor: FormID(1), clip: Self.clip(), models: [])
        let head = try ActorAnimationPlayback(
            actor: FormID(1), clip: Self.clip(), models: [], posesSeveredHead: true
        )
        let still = new.clip
        old.play(clip, startingAt: 100, forSeconds: 50)
        old.weaponsDrawn = true
        RenderScene(instances: [], animations: [head, new])
            .continueActors(of: RenderScene(instances: [], animations: [old]))
        #expect(new.clip === clip)
        #expect(head.clip !== clip)
        #expect(new.weaponsDrawn)
        _ = new.skeletonPose(at: 151)
        #expect(new.clip === still)
    }

    /// The scene draws an idle from the idle's start, not from the world clock.
    @Test func anIdleDrawsFromItsOwnStart() throws {
        let clip = try Self.clip()
        let into = clip.animation.duration / 2
        let bodies = [1, 2].map {
            ActorAnimationPlayback(actor: FormID($0), clip: clip, models: [])
        }
        #expect(bodies[0].sharedClipKey == bodies[1].sharedClipKey)
        bodies[0].play(clip, startingAt: 100, forSeconds: 1000)
        bodies[1].play(clip, startingAt: 100 + into, forSeconds: 1000)
        #expect(bodies[0].sharedClipKey != bodies[1].sharedClipKey)
        #expect(bodies[0].sampleSharedPose(at: 100 + into)?.matrices
            == clip.worldPose(at: into)?.matrices)
        #expect(bodies[1].sampleSharedPose(at: 100 + into)?.matrices
            == clip.worldPose(at: 0)?.matrices)
    }

    /// The clip's root motion runs from the idle's start, so the pose must too.
    @Test func aRebuiltBodyGoesOnWithTheClipWhereItWas() throws {
        let clip = try Self.clip()
        let into = clip.animation.duration / 2
        idles.sessions[Self.dragon] = IdleCoordinator.Session(
            playing: IdleCoordinator.Playing(clip: clip, start: -into, end: 10)
        )
        let body = ActorAnimationPlayback(actor: FormID(0x32DB7), clip: clip, models: [])
        idles.actorPlayback = { _ in body }
        idles.advance()
        let drawn = body.skeletonPose(at: 0)?.matrices
        #expect(drawn == clip.worldPose(at: into)?.matrices)
        #expect(drawn != clip.worldPose(at: 0)?.matrices)
    }

    @Test func aDeadActorDropsItsWaitingIdle() throws {
        idles.sessions[Self.dragon] = try IdleCoordinator.Session(
            playing: entry(end: .infinity, throughGraph: true),
            scripted: SavedIdlePlay(idle: Self.bite)
        )
        idles.sendScripted(
            on: IdleActorPresence(key: Self.dragon, feet: .zero, procedure: nil, isDead: true),
            entryWaited: false
        )
        #expect(idles.sessions[Self.dragon]?.scripted == nil)
        #expect(idles.reports[Self.dragon] == nil)
    }

    /// An entry that ends by itself, or that the graph has already, holds nothing back.
    @Test func onlyAnEntryTheGraphStillWaitsForIsPending() throws {
        world.ownGraphs = [Self.dragon]
        #expect(!idles.entryIsPending(of: Self.dragon))
        for (playing, pending) in try [
            (entry(end: .infinity), true), (entry(end: 5), false),
            (entry(end: .infinity, throughGraph: true), false)
        ] {
            idles.sessions[Self.dragon] = IdleCoordinator.Session(playing: playing)
            #expect(idles.entryIsPending(of: Self.dragon) == pending)
        }
    }

    /// An actor that is enabled again has no seat and no idle, a waiting one included.
    @Test func aRestartDropsTheEntryAndTheWaitingIdle() {
        enter()
        idles.sessions[Self.dragon]?.scripted = SavedIdlePlay(idle: Self.bite)
        idles.startAnew(Self.dragon)
        #expect(idles.sessions[Self.dragon] == nil)
        #expect(idles.furnitureUses[Self.dragon] == nil)
        idles.advance()
        #expect(idles.sessions[Self.dragon] == nil)
    }
}
