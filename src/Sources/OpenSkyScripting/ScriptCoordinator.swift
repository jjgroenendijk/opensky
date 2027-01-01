// The session's Papyrus VM, its world bridge, and its state reads.
// Without game data there is no VM, and the readout shows `ScriptsSnapshot.empty`.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsPEX
public import OpenSkyGameData
import OpenSkyQuestsInterface
public import OpenSkyScriptingInterface
public import OpenSkyWorldState
import Synchronization

/// What `ScriptCoordinator` reads from the live session.
@MainActor
public protocol ScriptWorld: AnyObject {
    /// The reference under the crosshair, nil when nothing is targeted.
    var crosshairReference: FormID? { get }
    /// Nil when the reference is not resident.
    func referenceKey(formID: FormID) -> ReferenceKey?
    var gameClock: GameClock? { get }
    /// The location of the player's cell, `.some(nil)` in the wilderness. Nil while the
    /// cell is not resident, so a cell that streams in is not a move.
    var playerLocation: ResolvedFormID?? { get }
    /// How often the player was put at a new place. A walk over a cell border and a load do
    /// not count.
    var playerPlacements: Int { get }
    /// The location of each loaded actor's cell but the player's, nil in the wilderness.
    func actorLocations() -> [ReferenceKey: ResolvedFormID?]
    /// The location of a cell, loaded or not, `.some(nil)` in the wilderness. Nil for a cell
    /// the game data does not know.
    func location(ofCell cell: CellSceneLocation, worldspace: String?) -> ResolvedFormID??
}

@MainActor
public final class ScriptCoordinator {
    /// Nil without game data.
    public let runtime: PapyrusWorldRuntime?
    /// The seam natives reach the world through.
    public let bridge: PapyrusWorldStateBridge?
    /// Scripts with their ancestors, loaded off the main actor once play starts.
    private let scripts: AssetLoader<String, [PexFile]>?
    /// Reads a script with its ancestors. Any thread may call it.
    let readChain: (@Sendable (String) throws -> [PexFile])?
    weak let world: (any ScriptWorld)?
    /// The player's location at the last frame. The outer nil means no frame has read it.
    private var lastPlayerLocation: ResolvedFormID??
    private let actorLocationWatch = ActorLocationWatch()
    /// The player's placements the quest queue has seen. The first one of a new game counts.
    private var seenPlacements = 0

    /// Without game data there is no VM, and every call does nothing.
    public convenience init(world: any ScriptWorld) {
        self.init(world: world, runtime: nil, bridge: nil)
    }

    /// Takes a VM built elsewhere, such as a test fixture's.
    public convenience init(
        world: any ScriptWorld, runtime: PapyrusWorldRuntime?, bridge: PapyrusWorldStateBridge?
    ) {
        self.init(world: world, runtime: runtime, bridge: bridge, readChain: nil)
    }

    /// The same, with `readScript` as the source of the scripts that the VM does not hold.
    convenience init(
        world: any ScriptWorld, runtime: PapyrusWorldRuntime, bridge: PapyrusWorldStateBridge,
        readScript: @escaping @Sendable (String) throws -> PexFile
    ) {
        self.init(
            world: world, runtime: runtime, bridge: bridge,
            readChain: Self.chainLoad(readScript: readScript)
        )
    }

    /// The VM's registry owns the bridge, so the bridge holds the VM weakly.
    private init(
        world: any ScriptWorld,
        runtime: PapyrusWorldRuntime?,
        bridge: PapyrusWorldStateBridge?,
        readChain: (@Sendable (String) throws -> [PexFile])?
    ) {
        self.world = world
        self.runtime = runtime
        self.bridge = bridge
        self.readChain = readChain
        scripts = readChain.map { AssetLoader(load: $0) }
        bridge?.world = runtime
        runtime?.runtime.isActorForm = { [weak bridge, weak runtime] handle in
            guard let key = runtime?.referenceKey(for: handle), let bridge else { return false }
            if key == bridge.playerKey {
                return true
            }
            guard let base = bridge.baseObject(of: key) else { return false }
            return bridge.menus?.recordFlags(ofBase: base) != nil
        }
    }

    /// Builds the VM over `bridge`, with scripts decoded on demand from `fileSystem`.
    public convenience init(
        world: any ScriptWorld,
        bridge: PapyrusWorldStateBridge,
        fileSystem: any GameFileSource,
        logBook: ScriptLogBook = ScriptLogBook()
    ) {
        logBook.closeUserLogs()
        let runtime = PapyrusWorldRuntime(runtime: PapyrusRuntime(
            files: [],
            nativeDispatch: PapyrusNativeFunctions.standardRegistry(
                context: PapyrusNativeContext(world: bridge, logBook: logBook)
            )
        ))
        runtime.runtime.nativeTiming = .game
        runtime.runtime.scriptLog.book = logBook
        // Session start runs before the first frame, so it may load at once.
        runtime.scriptProvider = Self.scriptProvider(fileSystem: fileSystem)
        self.init(
            world: world,
            runtime: runtime,
            bridge: bridge,
            readScript: { name in
                try PexScriptLoader.load(name) { try fileSystem.contents(forPath: $0) }
            }
        )
    }

    /// Starts the scripts of the quests that already run. Session start calls it once.
    public func startQuestScripts() {
        let started = bridge?.attachRunningQuestScripts() ?? 0
        Self.logger.info("[INFO] quest scripts instantiated: \(started, privacy: .public)")
    }

    /// Starts the scripts of every persistent reference. The session start calls it before
    /// the start-game pass, and a load does it again.
    public func attachPersistentReferences() {
        let attached = bridge?.questScripts.attachPersistentReferences() ?? 0
        Self.logger.info(
            "[INFO] persistent reference scripts instantiated: \(attached, privacy: .public)"
        )
    }

    /// The frame's drain point. The first call is the first frame: from then on,
    /// scripts load off the main actor, and work that waits for one runs here.
    public func drainLoads() {
        guard let runtime, let scripts else { return }
        scripts.drain()
        if runtime.scriptLibrary == nil {
            runtime.scriptLibrary = { [weak scripts] name in
                guard let scripts else { return .failed(AssetLoadFailure(reason: "no loader")) }
                let key = PapyrusRuntime.key(name)
                let state = scripts.state(of: key)
                switch state {
                case .ready: scripts.evict { $0 == key }
                case let .failed(failure): Self.logUnavailable(name, failure)
                case .loading: break
                }
                return state
            }
        }
        runtime.lifecycle.retryDeferredScriptWork()
    }

    /// The player slept from `start` to `end`, in game days passed; time has already passed.
    public func reportSleepStart(start: Double, end: Double) {
        bridge?.world?.scriptEvents.queueSleepStart(start: start, end: end)
    }

    public func reportSleepStop(interrupted: Bool) {
        bridge?.world?.scriptEvents.queueSleepStop(interrupted: interrupted)
    }

    /// The renderer gates `delta`, so a menu-paused frame advances nothing. `realTime` is
    /// the frame's time without a slowed world, which the script clock counts.
    public func advance(delta: Float, realTime: Float? = nil) {
        queueLocationChanges()
        emptyQuestQueueAfterMove()
        bridge?.advanceFrame(by: delta)
        _ = runtime?.scriptEvents.advance(
            delta: PapyrusWaitRules.clockSeconds(frame: realTime ?? delta),
            gameClock: world?.gameClock
        )
    }

    /// The quest queue has no time budget after a move of the player
    /// (docs/skyrim/quests/start-and-stop.md#the-time-budget).
    private func emptyQuestQueueAfterMove() {
        guard let placements = world?.playerPlacements, placements != seenPlacements
        else { return }
        seenPlacements = placements
        bridge?.questScripts.emptyQueue()
    }

    /// One script step after a rest ended, so game-time timers and `WaitGameTime` see the
    /// new hour. A zero delta alone runs no step.
    public func advanceRestStep() {
        advance(delta: 0)
        _ = runtime?.scriptEvents.stepFixed(gameClock: world?.gameClock)
    }

    /// Time a menu pauses the world for. Only `WaitMenuMode` counts it.
    public func advanceMenuTime(delta: Float) {
        runtime?.timers.advanceMenuTime(delta: PapyrusWaitRules.clockSeconds(frame: delta))
    }

    /// The scripts of the old session go first. Quest instances come next, so saved variables
    /// have somewhere to go, and timers and calls last, because each one names an instance
    /// that must already exist. The player's scripts then hear `OnPlayerLoadGame`.
    public func restore(
        instances: [PapyrusInstanceState], timers: [PapyrusTimerState],
        calls: PapyrusCallSnapshot = .empty
    ) {
        // The placement of the player by a load is no move.
        seenPlacements = world?.playerPlacements ?? 0
        runtime?.lifecycle.resetSession()
        attachPersistentReferences()
        bridge?.attachRunningQuestScripts()
        bridge?.itemScripts.startAll()
        runtime?.compareTypes(with: calls.scriptTypes)
        runtime?.lifecycle.restore(instanceStates: instances)
        runtime?.lifecycle.restore(timerStates: timers)
        runtime?.lifecycle.restore(calls: calls)
        runtime?.scriptEvents.queuePlayerLoadGame()
        bridge?.skipJournals()
        lastPlayerLocation = nil
        actorLocationWatch.reset(bridge: bridge)
    }

    /// The first frame only records the location: the player started there and did not move.
    private func queueLocationChanges() {
        queuePlayerLocationChange()
        queueActorLocationChanges()
    }

    private func queueActorLocationChanges() {
        guard let runtime, let world else { return }
        for change in actorLocationWatch.changes(in: world, bridge: bridge) {
            if runtime.instanceKeys(on: change.actor).isEmpty {
                _ = runtime.attachOnUse?(change.actor)
            }
            runtime.scriptEvents.queueLocationChange(
                actor: change.actor, from: change.old, to: change.new
            )
        }
    }

    private func queuePlayerLocationChange() {
        guard let runtime, case let .some(location) = world?.playerLocation else { return }
        defer { lastPlayerLocation = .some(location) }
        guard case let .some(previous) = lastPlayerLocation, previous != location else { return }
        runtime.scriptEvents.queueLocationChange(actor: .player, from: previous, to: location)
    }

    /// A script that fails to load is logged once, because `PapyrusWorldRuntime`
    /// remembers the miss. A broken mod script must not stop streaming.
    private static func scriptProvider(
        fileSystem: any GameFileSource
    ) -> (String) -> PexFile? {
        let loader = PexScriptLoader(fileSystem: fileSystem)
        return { name in
            do {
                return try loader.load(name)
            } catch {
                logUnavailable(name, AssetLoadFailure(error))
                return nil
            }
        }
    }

    /// The worker's load: the script, then each ancestor that loads. Parsed files
    /// stay in a worker-side cache, because most scripts share a few ancestors.
    private static func chainLoad(
        readScript: @escaping @Sendable (String) throws -> PexFile
    ) -> @Sendable (String) throws -> [PexFile] {
        let parsed = PexParseCache()
        let load: @Sendable (String) throws -> PexFile = { name in
            let key = PapyrusRuntime.key(name)
            if let cached = parsed.files.withLock({ $0[key] }) {
                return cached
            }
            let file = try readScript(name)
            parsed.files.withLock { $0[key] = file }
            return file
        }
        return { name in
            var chain = try [load(name)]
            var visited: Set<String> = [PapyrusRuntime.key(name)]
            var current = name
            while
                let parent = chain.last?.objects
                    .first(where: { PapyrusRuntime.key($0.name) == PapyrusRuntime.key(current) })?
                    .parentClassName,
                !parent.isEmpty,
                visited.insert(PapyrusRuntime.key(parent)).inserted,
                let file = attempt({ try load(parent) })
            {
                chain.append(file)
                current = parent
            }
            return chain
        }
    }

    static func logUnavailable(_ name: String, _ failure: AssetLoadFailure) {
        logger.warning(
            """
            [WARNING] script \(name, privacy: .public) unavailable: \
            \(failure.reason, privacy: .public)
            """
        )
    }

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "Papyrus"
    )
}

extension ScriptCoordinator {
    /// Targets the crosshair. An unresolved FormID still shows as itself, so the
    /// readout never goes blank while the crosshair is on something.
    public var scriptsSnapshot: ScriptsSnapshot {
        var snapshot = targetedSnapshot
        snapshot.scriptedMoveCount = bridge?.runState.translations.count ?? 0
        return snapshot
    }

    private var targetedSnapshot: ScriptsSnapshot {
        guard let runtime else { return .empty }
        let running = bridge?.questRuntime?.runningQuests().count ?? 0
        let failures = bridge?.runState.questAliasFillFailures ?? 0
        guard let formID = world?.crosshairReference else {
            return runtime.readouts.scriptsSnapshot(
                runningQuestCount: running, questAliasFillFailures: failures
            )
        }
        guard let key = world?.referenceKey(formID: formID) else {
            return runtime.readouts.scriptsSnapshot(
                targetDescription: formID.description,
                runningQuestCount: running,
                questAliasFillFailures: failures
            )
        }
        let state = bridge
            .flatMap { ScriptsReadout.scriptStateText($0.scriptedState(of: key)) }
        return runtime.readouts.scriptsSnapshot(
            target: key,
            targetDescription: [key.description, state].compactMap(\.self)
                .joined(separator: "  "),
            runningQuestCount: running,
            questAliasFillFailures: failures
        )
    }

    /// Freezes only the VM, not the world, so a mid-event VM can be inspected.
    func setScriptsPaused(_ paused: Bool) {
        runtime?.isPaused = paused
    }

    /// The runtime clamps `ticks`, so a stray value cannot stall the frame.
    func stepScripts(ticks: Int) {
        runtime?.readouts.burst(ticks: ticks, gameClock: world?.gameClock)
    }
}

nonisolated private final class PexParseCache: Sendable {
    let files = Mutex<[String: PexFile]>([:])
}
