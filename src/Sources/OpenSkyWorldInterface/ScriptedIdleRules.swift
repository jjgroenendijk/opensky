// Papyrus `PlayIdle`: the cases that refuse an idle at once, and what the call returns.
// See docs/skyrim/animation/idle-runtime.md#papyrus-playidle.

public import OpenSkyConditions

/// Why `PlayIdle` returned false.
nonisolated public enum ScriptedIdleRefusal: String, Equatable, Sendable {
    case noProcess = "has no AI process"
    case sitting = "the actor gets in or out of furniture"
    case deadOrKnockedDown = "the actor is dead or knocked down"
    case otherTree = "the race does not use the idle's tree"
    case conditions = "the idle's conditions failed"
    case noGraph = "the actor's behavior graph does not run yet"
    case graphRefused = "no graph took the event"
}

/// The facts the refusals read about one actor.
nonisolated public struct ScriptedIdleActor: Equatable, Sendable {
    public var isLoaded: Bool
    public var sitState: FurnitureUse.SitState
    public var isDead: Bool
    public var isKnockedDown: Bool
    /// The folder above `Behaviors` of the actor's own project, lowercased; nil unknown.
    public var projectFolder: String?

    public init(
        isLoaded: Bool, sitState: FurnitureUse.SitState = .notSitting, isDead: Bool = false,
        isKnockedDown: Bool = false, projectFolder: String? = nil
    ) {
        self.isLoaded = isLoaded
        self.sitState = sitState
        self.isDead = isDead
        self.isKnockedDown = isKnockedDown
        self.projectFolder = projectFolder
    }
}

nonisolated public enum ScriptedIdleRules {
    public static let forceIdleStopVariable = "bForceIdleStop"

    /// The refusal before any idle is picked. `idleFolder` is the project folder of the
    /// idle's behaviour file, or its nearest ancestor's.
    public static func refusal(
        _ actor: ScriptedIdleActor, idleFolder: String?
    ) -> ScriptedIdleRefusal? {
        guard actor.isLoaded else { return .noProcess }
        // Sit states 1, 2, and 4 refuse; 3 (seated) and 0 do not.
        if actor.sitState != .notSitting, actor.sitState != .sitting {
            return .sitting
        }
        if actor.isDead || actor.isKnockedDown {
            return .deadOrKnockedDown
        }
        if let own = actor.projectFolder, let idleFolder, own != idleFolder {
            return .otherTree
        }
        return nil
    }

    /// What `PlayIdle` returns after the idle was asked for: true while its clips load,
    /// because the graph is asked later; else whether the graph took the event.
    public static func result(_ report: IdleReport?, tookEvent: Bool) -> ScriptedIdleRefusal? {
        guard let report, report.chosen != nil else { return .conditions }
        if report.failure == "loading" {
            return nil
        }
        return tookEvent ? nil : .graphRefused
    }
}
