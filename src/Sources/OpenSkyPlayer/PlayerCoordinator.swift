// The shell of the player: loads both behavior graphs as a late asset, assembles the body and
// the first-person arms, and rebuilds them when the equipped set changes. A race with its
// own project, such as a beast form, swaps in that graph alone. A load failure is recorded
// and shown, not retried, because it is a fact about the install. See
// docs/opensky/core/coordinators.md and docs/skyrim/actors/beast-forms.md.

import Foundation
import OpenSkyBehavior
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyRendering
public import OpenSkyWorldInterface

/// Owns the player graphs and body state, and reads the world through `PlayerWorld`.
public final class PlayerCoordinator {
    static let logger = EngineLogger(subsystem: "nl.jjgroenendijk.opensky", category: "CellStream")

    let input: CameraInputState
    weak let world: (any PlayerWorld)?
    /// Nil without game data; then there is no body and no failure to report.
    private let source: (any PlayerRigSource)?
    private let graphLoads: (any AssetLoadWorking<PlayerGraphKind, PlayerGraphDecode>)?
    /// Decoded graphs that wait for the other one, so both attach together.
    private var decodedGraphs: [PlayerGraphKind: PlayerGraphDecode] = [:]
    /// Bumped by each rebuild, so a rig assembled for an older set is dropped.
    private var generation = 0
    /// Held so it stays alive for the session.
    public private(set) var graph: PlayerBehaviorGraph?
    /// Runs beside the third-person graph; the camera mode decides which is drawn.
    public private(set) var firstPersonGraph: PlayerBehaviorGraph?
    /// The race project `graph` runs, or nil for the character graphs.
    public private(set) var graphProject: String?
    /// The character graphs, kept while a race graph runs so the change back is instant.
    private var characterGraphs: (graph: PlayerBehaviorGraph, firstPerson: PlayerBehaviorGraph?)?
    /// The race project being loaded, and the one that failed to load.
    private var loadingProject: String?
    private var failedProject: String?
    /// The graph of a new race, which waits for the clips of its base set.
    private var arrivingRace: (project: String, graph: PlayerBehaviorGraph)?
    /// A save was loaded, and its race shows without that wait.
    private var isBehindSave = false
    /// The graphs of a loaded save, until the graphs of its race run.
    var waitingGraphs: SavedActorGraphs?
    /// Why the race project did not load. The body then rebuilds on the character graphs.
    public private(set) var raceGraphFailureReason: String?
    /// The set the newest rigs were requested for, to detect a change.
    private var equipped: [FormID]?
    private var leftHand: LeftHandHold?
    private var appearance: PlayerAppearanceOverride?
    /// The eye texture the drawn body was built with.
    private var builtEyeTextureSet: FormID?
    /// `Actor.SetEyeTexture` on the player. It lasts until the body's 3D reloads.
    public var eyeTextureSet: FormID?
    /// The shown rigs' playbacks, which take the draw state each frame.
    private var rigAnimations: [Bool: SkinnedPosePlayback] = [:]
    /// Why there is no body, when there is none.
    public private(set) var failureReason: String?
    /// Kept apart from `failureReason`: an install can have a working
    /// third-person set and a broken `_1stperson` one.
    private(set) var firstPersonFailureReason: String?

    /// The coordinator is whole without its graphs: `requestBody()` starts
    /// their loads, and a later `drainClipLoads()` attaches them.
    public init(
        input: CameraInputState,
        world: any PlayerWorld,
        source: (any PlayerRigSource)?,
        graphWorker: (any AssetLoadWorking<PlayerGraphKind, PlayerGraphDecode>)? = nil
    ) {
        self.input = input
        self.world = world
        self.source = source
        guard let source else {
            graphLoads = nil
            return
        }
        guard let fileSystem = source.playerAssetFileSystem else {
            graphLoads = nil
            failureReason = PlayerBodyError.noFileSystem.localizedDescription
            return
        }
        graphLoads = graphWorker
            ?? SerialAssetLoadWorker(load: PlayerGraphKind.loader(fileSystem: fileSystem))
    }

    /// Starts both graph loads. The body appears at a later drain.
    public func requestBody() {
        guard let graphLoads, graph == nil, decodedGraphs.isEmpty else { return }
        graphLoads.submit(.thirdPerson, priority: .needed)
        graphLoads.submit(.firstPerson, priority: .needed)
    }

    /// Moves finished clip loads and rigs in. Runs at the frame's drain point.
    public func drainClipLoads() {
        GraphDrain(owner: self).drainGraphs()
        followRaceProject()
        showArrivedRace()
        if loadingProject == nil {
            isBehindSave = false
        }
        putSavedGraphs()
        graph?.clips.drain()
        firstPersonGraph?.clips.drain()
        drainRigs()
    }

    /// The race of a loaded save does not wait for its clips
    /// (docs/skyrim/animation/clip-loading.md#when-an-actor-holds-them).
    public func saveLoaded() {
        isBehindSave = true
    }

    /// The locomotion bridge drops every write until a graph is attached.
    func attach(graph: PlayerBehaviorGraph, firstPerson: Result<PlayerBehaviorGraph, any Error>) {
        self.graph = graph
        world?.playerLocomotion?.attach(graph: graph.instance)
        switch firstPerson {
        case let .success(firstPersonGraph):
            self.firstPersonGraph = firstPersonGraph
            world?.playerLocomotion?.attachFirstPerson(graph: firstPersonGraph.instance)
        case let .failure(error as PlayerBehaviorGraphError):
            firstPersonFailureReason = PlayerBodyError.behavior(error).localizedDescription
            Self.logger.error(
                "[ERROR] first-person graph: \(String(describing: error), privacy: .public)"
            )
        case let .failure(error):
            firstPersonFailureReason = String(describing: error)
        }
        characterGraphs = (graph, firstPersonGraph)
        rebuildBody()
    }

    /// The race project the body should run: the world's, unless it failed to load or
    /// is the male character project the character graphs already run.
    var wantedProject: String? {
        guard
            let wanted = world?.playerBehaviorProject, wanted != failedProject,
            wanted.lowercased() != PlayerBehaviorGraph.characterProjectPath
        else {
            return nil
        }
        return wanted
    }

    /// A race change loads that race's graph, or puts the character graphs back.
    private func followRaceProject() {
        guard let characterGraphs, wantedProject != graphProject else { return }
        guard let wanted = wantedProject else {
            (loadingProject, arrivingRace) = (nil, nil)
            show(graph: characterGraphs.graph, firstPerson: characterGraphs.firstPerson, nil)
            return
        }
        guard loadingProject != wanted else { return }
        loadingProject = wanted
        arrivingRace = nil
        graphLoads?.submit(.race(wanted), priority: .needed)
    }

    /// A beast form's graph runs alone, with no first-person rig. The female character
    /// project keeps the first-person graph, which both sexes share.
    private func attachRace(_ project: String, _ result: PlayerGraphDecode) {
        guard project == loadingProject else { return }
        guard let fileSystem = source?.playerAssetFileSystem else {
            loadingProject = nil
            return
        }
        switch result {
        case let .success(files):
            arrivingRace = (project, PlayerBehaviorGraph.build(
                files, fileSystem: fileSystem, clipWorker: Self.clipWorker(fileSystem),
                waitsForSets: !isBehindSave
            ))
        case let .failure(error):
            loadingProject = nil
            failedProject = project
            raceGraphFailureReason = PlayerBodyError.behavior(error).localizedDescription
            Self.logger.error(
                "[ERROR] race behavior graph: \(String(describing: error), privacy: .public)"
            )
            rebuildBody()
        }
    }

    /// The old race stays until the base set of the new one is loaded
    /// (docs/skyrim/animation/clip-loading.md#a-change-of-weapons).
    private func showArrivedRace() {
        guard let arriving = arrivingRace else { return }
        arriving.graph.clips.drain()
        guard isBehindSave || arriving.graph.instance.clipSets?.isBaseReady ?? true else {
            return
        }
        (loadingProject, arrivingRace) = (nil, nil)
        let sharesFirstPerson = PlayerBehaviorGraph.isCharacterProject(arriving.project)
        show(
            graph: arriving.graph,
            firstPerson: sharesFirstPerson ? characterGraphs?.firstPerson : nil,
            arriving.project
        )
    }

    private func show(
        graph: PlayerBehaviorGraph, firstPerson: PlayerBehaviorGraph?, _ project: String?
    ) {
        self.graph = graph
        firstPersonGraph = firstPerson
        graphProject = project
        world?.playerLocomotion?.attach(graph: graph.instance)
        world?.playerLocomotion?.attachFirstPerson(graph: firstPerson?.instance)
        rebuildBody()
    }

    /// Equipment changes come from the readout, a menu, or a script, so the body
    /// watches the resulting set. One array comparison per frame.
    public func refreshBody() {
        for animation in rigAnimations.values {
            animation.weaponsDrawn = world?.playerWeaponsDrawn ?? false
        }
        guard
            world?.playerEquippedSet != equipped
            || world?.playerLeftHand != leftHand
            || world?.playerAppearanceOverride != appearance
            || eyeTextureSet != builtEyeTextureSet
        else { return }
        rebuildBody()
    }

    /// Both rigs are built from one equipped set, so an equip change reaches both.
    func rebuildBody() {
        guard let source, let world, graph != nil, wantedProject == graphProject else { return }
        let equipped = world.playerEquippedSet
        let appearance = world.playerAppearanceOverride
        (self.equipped, leftHand) = (equipped, world.playerLeftHand)
        self.appearance = appearance
        builtEyeTextureSet = eyeTextureSet
        generation += 1
        for firstPerson in firstPersonGraph == nil ? [false] : [false, true] {
            var request = PlayerRigRequest(
                generation: generation, firstPerson: firstPerson,
                equipped: equipped, appearance: appearance, eyeTextureSet: eyeTextureSet
            )
            request.leftHand = leftHand
            if firstPerson {
                request.firstPersonSkeletonPath = world.firstPersonSkeletonPath
            }
            source.requestPlayerRig(request)
        }
    }

    func drainRigs() {
        guard let source else { return }
        for loaded in source.drainPlayerRigs() where loaded.request.generation == generation {
            if loaded.request.firstPerson {
                showFirstPersonRig(loaded.result)
            } else {
                showBody(loaded.result)
            }
        }
    }

    private func showBody(_ result: Result<PlayerRenderRig, PlayerBodyError>) {
        guard let graph, let world, let locomotion = world.playerLocomotion else { return }
        switch result {
        case let .success(rig):
            failureReason = nil
            do {
                let body = PlayerBody(rig: rig, skeleton: graph.skeleton, pose: locomotion.pose)
                try world.showPlayerBody(body)
                rigAnimations[false] = body.animation
            } catch {
                failureReason = String(describing: error)
                Self.logger.error(
                    "[ERROR] player body attach: \(String(describing: error), privacy: .public)"
                )
            }
        case let .failure(error):
            failureReason = error.localizedDescription
            Self.logger.warning("player body: \(String(describing: error), privacy: .public)")
        }
    }

    private func showFirstPersonRig(_ result: Result<PlayerRenderRig, PlayerBodyError>) {
        guard let firstPersonGraph, let world, let locomotion = world.playerLocomotion else {
            return
        }
        switch result {
        case let .success(assembly):
            firstPersonFailureReason = nil
            let rig = PlayerFirstPersonRig(
                rig: assembly, skeleton: firstPersonGraph.skeleton,
                pose: locomotion.firstPersonPose
            )
            do {
                try world.showFirstPersonRig(rig)
                rigAnimations[true] = rig.animation
            } catch {
                let text = String(describing: error)
                firstPersonFailureReason = text
                Self.logger.error("[ERROR] first-person arms attach: \(text, privacy: .public)")
            }
        case let .failure(error):
            firstPersonFailureReason = error.localizedDescription
            Self.logger.warning("first-person arms: \(String(describing: error), privacy: .public)")
        }
    }
}

extension PlayerCoordinator {
    /// Clips read in one order with those of the actors
    /// (docs/opensky/decisions/concurrency.md).
    private static func clipWorker(
        _ fileSystem: any GameFileSource
    ) -> SerialAssetLoadWorker<String, SplineBehaviorClip> {
        SerialAssetLoadWorker(
            queue: AssetLoadQueue.clips,
            load: InstallBehaviorClipSource.load(fileSystem: fileSystem)
        )
    }
}

/// The two graphs the player runs side by side, and a race's own project in their place.
nonisolated public enum PlayerGraphKind: Hashable, Sendable {
    case thirdPerson
    case firstPerson
    case race(String)

    /// Decodes one graph's files; it runs on a load worker, off the main actor.
    public static func loader(
        fileSystem: any GameFileSource
    ) -> @Sendable (PlayerGraphKind) -> PlayerGraphDecode {
        let library = ClipSetLibrary(files: fileSystem)
        return { kind in
            Result { () throws(PlayerBehaviorGraphError) in
                switch kind {
                case .thirdPerson:
                    try PlayerBehaviorGraphFiles.decode(fileSystem: fileSystem)
                        .adding(library, project: PlayerBehaviorGraph.characterProjectPath)
                case .firstPerson:
                    try PlayerBehaviorGraphFiles.decode(
                        fileSystem: fileSystem,
                        behaviorPath: PlayerBehaviorGraph.firstPersonBehaviorPath,
                        skeletonPath: PlayerBehaviorGraph.firstPersonSkeletonPath,
                        characterPath: PlayerBehaviorGraph.firstPersonCharacterPath
                    ).adding(library, project: PlayerBehaviorGraph.firstPersonCharacterPath)
                case let .race(project):
                    try PlayerBehaviorGraphFiles.decode(
                        fileSystem: fileSystem, projectPath: project
                    ).adding(library, project: project)
                }
            }
        }
    }
}

public typealias PlayerGraphDecode = Result<PlayerBehaviorGraphFiles, PlayerBehaviorGraphError>

extension PlayerCoordinator {
    /// Collects the finished graph loads.
    struct GraphDrain {
        let owner: PlayerCoordinator
    }
}

extension PlayerCoordinator.GraphDrain {
    func drainGraphs() {
        guard let graphLoads = owner.graphLoads else { return }
        for completion in graphLoads.takeFinished() {
            let result = completion.result
                .mapError { PlayerBehaviorGraphError.invalid($0.reason) }
                .flatMap(\.self)
            if case let .race(project) = completion.key {
                owner.attachRace(project, result)
            } else {
                owner.decodedGraphs[completion.key] = result
            }
        }
        guard
            owner.graph == nil,
            let thirdPerson = owner.decodedGraphs[.thirdPerson],
            let firstPerson = owner.decodedGraphs[.firstPerson],
            let fileSystem = owner.source?.playerAssetFileSystem
        else { return }
        owner.decodedGraphs = [:]
        let build = { (files: PlayerBehaviorGraphFiles) in
            PlayerBehaviorGraph.build(
                files, fileSystem: fileSystem, clipWorker: PlayerCoordinator.clipWorker(fileSystem)
            )
        }
        switch thirdPerson {
        case let .success(files):
            owner.attach(
                graph: build(files),
                firstPerson: firstPerson.map(build).mapError { $0 as any Error }
            )
        case let .failure(error):
            owner.failureReason = PlayerBodyError.behavior(error).localizedDescription
            PlayerCoordinator.logger.error(
                "[ERROR] player behavior graph: \(String(describing: error), privacy: .public)"
            )
        }
    }
}
