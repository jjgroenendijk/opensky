// A started graph publishes into the pose buffer its actor's playback reads.

@testable import OpenSkyActorPresentation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct ActorGraphStartTests {
    private static let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x600)

    @Test func aStartedGraphHandsItsPoseToThePlayback() throws {
        let started = try Self.started(behavior: BehaviorProjectFixture.behavior)
        let graphs = started.graphs
        #expect(graphs.pose(of: Self.actor) == nil)
        #expect(!started.playback.hasGraphPose)

        graphs.tick(deltaTime: 0)

        #expect(graphs.pose(of: Self.actor) != nil)
        #expect(started.playback.isGraphDriven)
        #expect(!started.playback.hasGraphPose, "a started graph has not stepped yet")
        graphs.tick(deltaTime: 1.0 / 60)
        #expect(started.playback.hasGraphPose)
        #expect(started.playback.hasBone(named: "Root"))
        #expect(started.playback.hasNode(named: "root"))
        #expect(!started.playback.hasNode(named: "WeaponArrow"))
        #expect(started.world.loadedWithoutGraph.isEmpty, "the graph loaded")
    }

    /// The sprint is read from the graph, so it counts once the graph shows it.
    @Test func aGraphSprintsUntilTheGraphsAreSwitchedOff() throws {
        let started = try Self.started(behavior: BehaviorProjectFixture.behavior)
        let graphs = started.graphs
        graphs.tick(deltaTime: 0)
        #expect(!graphs.isSprinting(Self.actor))
        graphs.setMotion(ActorGraphMotion(isMoving: true, isSprinting: true), for: Self.actor)
        graphs.tick(deltaTime: 1.0 / 60)
        #expect(graphs.isSprinting(Self.actor))
        graphs.isEnabled = false
        #expect(!graphs.isSprinting(Self.actor))
        #expect(graphs.pose(of: Self.actor) == nil)
        #expect(started.world.loadedWithoutGraph.isEmpty)
    }

    /// Until its project is loaded, an actor's graph is only on its way.
    @Test func aGraphIsStartingWhileItsProjectLoads() throws {
        let started = try Self.started(behavior: BehaviorProjectFixture.behavior)
        let graphs = started.graphs
        let path = started.world.candidate.projectPath
        let ready = try #require(graphs.projects[path])
        #expect(graphs.isStarting(Self.actor), "not seen yet")
        graphs.projects[path] = .loading
        graphs.tick(deltaTime: 0)
        #expect(graphs.isStarting(Self.actor))
        graphs.projects[path] = .failed("broken")
        graphs.tick(deltaTime: 0)
        #expect(!graphs.isStarting(Self.actor))
        graphs.projects[path] = ready
        graphs.tick(deltaTime: 0)
        #expect(!graphs.isStarting(Self.actor))
        #expect(graphs.pose(of: Self.actor) != nil)
    }

    /// A package's always sneak crouches a standing actor and keeps it standing still.
    @Test func sneakingWhileStandingKeepsTheActorStill() throws {
        let behavior = HKBBehaviorGraph(
            name: nil, userData: 0, variableMode: 0, rootGenerator: nil,
            rootGeneratorClassName: nil,
            data: BehaviorFixture.graphData(events: ["SneakStart", "SneakStop"]),
            unresolved: []
        )
        let graphs = try Self.started(behavior: behavior).graphs
        graphs.tick(deltaTime: 0)
        graphs.setSneaking(true, for: Self.actor)
        graphs.tick(deltaTime: 0.1)
        #expect(graphs.motions[Self.actor] == ActorGraphMotion(isSneaking: true))
        graphs.setSneaking(false, for: Self.actor)
        #expect(graphs.motions[Self.actor] == .still)
    }

    /// `StartSneaking` holds for one step. Then the actor goes back to the stance of its package.
    @Test(arguments: [false, true])
    func aScriptedSneakLastsOneStep(packageSneaks: Bool) throws {
        let behavior = HKBBehaviorGraph(
            name: nil, userData: 0, variableMode: 0, rootGenerator: nil,
            rootGeneratorClassName: nil,
            data: BehaviorFixture.graphData(events: ["SneakStart", "SneakStop"]),
            unresolved: []
        )
        let started = try Self.started(behavior: behavior)
        let graphs = started.graphs
        graphs.toggleSneakOnce(Self.actor)
        graphs.tick(deltaTime: 0)
        #expect(!graphs.isSneaking(Self.actor), "no graph ran yet")
        graphs.setSneaking(packageSneaks, for: Self.actor)
        graphs.tick(deltaTime: 0.1)
        let shown = { graphs.running[Self.actor]?.shown.isSneaking }
        #expect(shown() == packageSneaks)

        graphs.toggleSneakOnce(Self.actor)
        #expect(graphs.isSneaking(Self.actor) == !packageSneaks)
        graphs.tick(deltaTime: 0.1)
        #expect(shown() == !packageSneaks)
        graphs.tick(deltaTime: 0.1)
        #expect(shown() == packageSneaks)
        #expect(graphs.isSneaking(Self.actor) == packageSneaks)
        #expect(started.world.loadedWithoutGraph.isEmpty)
    }

    /// The mover's drive writes the motion each frame. A package's sneak stance holds
    /// through it, walking or standing, until the package lets it go.
    @Test func theDriveKeepsAPackageSneakStance() throws {
        let behavior = HKBBehaviorGraph(
            name: nil, userData: 0, variableMode: 0, rootGenerator: nil,
            rootGeneratorClassName: nil,
            data: BehaviorFixture.graphData(events: ["SneakStart", "SneakStop"]),
            unresolved: []
        )
        let graphs = try Self.started(behavior: behavior).graphs
        #expect(!graphs.isSneaking(Self.actor))
        graphs.setSneaking(true, for: Self.actor)
        #expect(graphs.isSneaking(Self.actor))
        graphs.setMotion(ActorGraphMotion(isMoving: true), for: Self.actor)
        #expect(graphs.motions[Self.actor] == ActorGraphMotion(isMoving: true, isSneaking: true))
        graphs.setMotion(.still, for: Self.actor)
        #expect(graphs.motions[Self.actor] == ActorGraphMotion(isSneaking: true))
        graphs.setSneaking(false, for: Self.actor)
        graphs.setMotion(ActorGraphMotion(isMoving: true), for: Self.actor)
        #expect(graphs.motions[Self.actor] == ActorGraphMotion(isMoving: true))
        #expect(!graphs.isSneaking(Self.actor))
    }

    /// The seat entry waits for the update after `moveStop`, so the graph has left its walk.
    @Test func anEventRaisedAsTheDriveStopsFollowsTheStop() throws {
        let behavior = HKBBehaviorGraph(
            name: nil, userData: 0, variableMode: 0, rootGenerator: nil,
            rootGeneratorClassName: nil,
            data: BehaviorFixture.graphData(events: ["moveStart", "moveStop", "Sit"]),
            unresolved: []
        )
        let started = try Self.started(behavior: behavior)
        let graphs = started.graphs
        graphs.tick(deltaTime: 0)
        graphs.setMotion(ActorGraphMotion(isMoving: true), for: Self.actor)
        graphs.tick(deltaTime: 0.1)
        graphs.setMotion(.still, for: Self.actor)

        #expect(graphs.raise("Sit", on: Self.actor))
        #expect(!graphs.raise("Unknown", on: Self.actor))
        graphs.tick(deltaTime: 0.1)
        #expect(graphs.readout(for: Self.actor)?.recentEvents.last == "moveStop")
        graphs.tick(deltaTime: 0.1)
        #expect(graphs.readout(for: Self.actor)?.recentEvents.last == "Sit")
    }

    /// A started graph answers its queries; a synced graph refuses an event the pair holds,
    /// and the root travel is collected until it is taken.
    @Test func aStartedGraphAnswersItsQueries() throws {
        let behavior = HKBBehaviorGraph(
            name: nil, userData: 0, variableMode: 0, rootGenerator: nil,
            rootGeneratorClassName: nil,
            data: BehaviorFixture.graphData(events: ["Sit"]), unresolved: []
        )
        let started = try Self.started(behavior: behavior)
        let graphs = started.graphs
        graphs.tick(deltaTime: 0)
        #expect(!graphs.wouldTake("Sit", on: Self.actor))
        #expect(graphs.variable(named: "bIsSynced", on: Self.actor) == nil)
        #expect(graphs.takeRootTravel(of: Self.actor, collecting: true) == .zero)
        #expect(graphs.takeRootTravel(of: Self.actor, collecting: false) == .zero)
        #expect(graphs.takeRootTravel(of: .generated(1), collecting: true) == nil)
        _ = graphs.handled("Sit", on: Self.actor)
    }

    /// A load ends the running graph. The next one goes on from the saved part, and hears that
    /// the actor does not walk any more.
    @Test func aLoadedSavePutsTheGraphBack() throws {
        let behavior = HKBBehaviorGraph(
            name: nil, userData: 0, variableMode: 0, rootGenerator: nil,
            rootGeneratorClassName: nil,
            data: BehaviorFixture.graphData(
                variables: [BehaviorVariableSpec("iMood", .int32, 1)],
                events: ["moveStart", "moveStop"]
            ), unresolved: []
        )
        let started = try Self.started(behavior: behavior)
        defer { withExtendedLifetime(started) {} }
        let graphs = started.graphs
        graphs.tick(deltaTime: 0)
        graphs.setMotion(ActorGraphMotion(isMoving: true), for: Self.actor)
        graphs.tick(deltaTime: 0.1)
        graphs.setVariable(.int(4), named: "iMood", on: Self.actor)
        let saved = graphs.savedGraphs()
        #expect(saved[Self.actor]?.motion == .moving)

        let other = ReferenceKey.generated(7)
        let old = graphs.instance(of: Self.actor)
        try graphs.restoreGraphs([Self.actor: #require(saved[Self.actor]), other: SavedActorGraphs(
            project: "x", graphs: [], motion: []
        )])
        #expect(graphs.instance(of: Self.actor) == nil)
        #expect(graphs.savedGraphs().count == 2, "an actor that is not loaded keeps its part")
        graphs.setMotion(.still, for: Self.actor)
        graphs.tick(deltaTime: 0.1)
        #expect(graphs.instance(of: Self.actor) !== old)
        #expect(graphs.variable(named: "iMood", on: Self.actor) == .int(4))
        #expect(graphs.readout(for: Self.actor)?.recentEvents == ["moveStop"])

        graphs.restoreGraphs([:])
        graphs.tick(deltaTime: 0.1)
        #expect(graphs.variable(named: "iMood", on: Self.actor) == .int(1))
    }
}

extension ActorGraphStartTests {
    /// The coordinator holds its world weakly, so the world rides along.
    private struct Started {
        let graphs: ActorGraphCoordinator
        let playback: ActorAnimationPlayback
        let world: OneActorGraphWorld
    }

    /// The actors of a loaded save show at once, until the loading screen closes.
    @Test(arguments: [false, true])
    func onlyAnActorBehindALoadedSaveSkipsTheWaitForItsClips(isLoaded: Bool) throws {
        let started = try Self.started(
            behavior: BehaviorProjectFixture.behavior,
            clipSets: ProjectClipSets(
                sets: [AnimationSet(
                    name: "base", triggers: [], conditions: [], attacks: [],
                    files: [AnimationSetFile(path: Self.slowClip)]
                )],
                clipPaths: [Self.slowClip]
            )
        )
        let graphs = started.graphs
        started.world.isActorGraphWorldCovered = true
        if isLoaded {
            graphs.saveLoaded()
        }
        graphs.tick(deltaTime: 0)
        try #expect(#require(graphs.instance(of: Self.actor)?.clipSets).waits == !isLoaded)
        started.world.isActorGraphWorldCovered = false
        graphs.tick(deltaTime: 0)
        graphs.startAnew(Self.actor)
        graphs.tick(deltaTime: 0)
        try #expect(#require(graphs.instance(of: Self.actor)?.clipSets).waits)
    }

    private static let slowClip = "meshes\\actors\\test\\animations\\slow.hkx"

    private static func started(
        behavior: HKBBehaviorGraph, clipSets: ProjectClipSets? = nil
    ) throws -> Started {
        let project = try BehaviorProjectFixture.asset()
        let asset = try BehaviorProjectAsset(
            projectPath: project.projectPath, behaviorPath: project.behaviorPath,
            objectGraph: BehaviorProjectFixture.objectGraph(), behavior: behavior,
            skeleton: BehaviorProjectFixture.rig, ragdollSkeleton: nil,
            rigPath: project.rigPath, clipPaths: []
        )
        let world = OneActorGraphWorld(ActorGraphCandidate(
            key: actor, projectPath: asset.projectPath, feet: .zero, rotationZ: 0
        ))
        let graphs = ActorGraphCoordinator(world: world) { nil }
        let loaded = LoadedActorGraphProject(
            asset: asset, referencePaths: [:], boneLOD: nil, speedSamples: nil, clipSets: clipSets
        )
        graphs.projects[asset.projectPath] = .ready(
            ActorGraphCoordinator.Project(loaded, files: InMemoryFileSource())
        )
        let clip = try BehaviorFixture.splineClip(boneIndex: 0)
        let playback = ActorAnimationPlayback(
            actor: FormID(0x600),
            clip: ActorAnimationClip(
                skeleton: BehaviorProjectFixture.rig, animation: clip.animation,
                binding: clip.binding
            ),
            models: []
        )
        graphs.actorPlayback = { _ in playback }
        return Started(graphs: graphs, playback: playback, world: world)
    }

    /// Rules that ask for a bone get the graph's pose, as the drawing does.
    @Test func boneReadersFollowTheGraphAndTheIdlesOwnStart() throws {
        let playback = try Self.started(behavior: BehaviorProjectFixture.behavior).playback
        let clip = playback.clip
        let still = try #require(clip.worldPose(at: 2))
        #expect(playback.namedPose(at: 2) == still.named)
        #expect(playback.orderedPose(at: 2) == still.matrices)

        let pose = SkinnedPoseBuffer()
        var bones = BehaviorProjectFixture.rig.referencePose
        bones[0] = HKABonePose(
            translation: bones[0].translation + SIMD3(0, 40, -60), rotation: bones[0].rotation,
            scale: bones[0].scale
        )
        pose.publish(bones)
        playback.attachGraph(skeleton: BehaviorProjectFixture.rig, pose: pose)
        let name = BehaviorProjectFixture.rig.boneNames[0]
        let moved = try #require(playback.namedPose(at: 2)?[name])
        #expect(moved != still.matrices[0])
        #expect(playback.orderedPose(at: 2)?.first == moved)
        #expect(playback.skeletonPose(at: 2)?.matrices.first == moved)

        let into = clip.animation.duration / 2
        playback.play(clip, startingAt: 3, forSeconds: 50)
        #expect(playback.namedPose(at: 3 + into) == clip.worldPose(at: into)?.named)
    }

    @Test func aRestartedGraphStartsAgainAtTheNextTick() throws {
        let started = try Self.started(behavior: BehaviorProjectFixture.behavior)
        let graphs = started.graphs
        graphs.tick(deltaTime: 0)
        graphs.setMotion(ActorGraphMotion(isMoving: true), for: Self.actor)
        let first = try #require(graphs.instance(of: Self.actor))
        graphs.startAnew(Self.actor)
        #expect(graphs.isStarting(Self.actor))
        #expect(graphs.lastVariables.isEmpty)
        #expect(graphs.motions.isEmpty)
        graphs.tick(deltaTime: 0)
        #expect(graphs.instance(of: Self.actor) !== first)
        #expect(!graphs.isStarting(Self.actor))
        #expect(started.world.loadedWithoutGraph.isEmpty)
    }
}
