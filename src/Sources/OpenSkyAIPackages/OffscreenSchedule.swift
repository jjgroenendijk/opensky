// Persistent actors no loaded cell holds keep their package schedules: at each update of its
// level an actor takes the package its schedule names and runs the cheap version of it.
// See docs/skyrim/actors/unloaded-actors.md.

public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

nonisolated public enum OffscreenScheduleCore {
    /// Game seconds between two updates of one actor, the Low level's interval: 54 at
    /// the default timescale of 20.
    static func updateSeconds(timescale: Float = GameClock.defaultTimescale) -> Double {
        AIProcessLevel.low.updateSeconds(timescale: timescale) ?? 0
    }

    /// True when an update is due: the first one, one after the interval, or after the
    /// clock went backwards.
    public static func isDue(now: Double, last: Double?, interval: Double) -> Bool {
        AIProcessRule.isDue(now: now, last: last, interval: interval)
    }

    /// The level of an unloaded actor. A worldspace's persistent cell is loaded with the
    /// worldspace, so an actor that stands in the loaded worldspace is Middle-low.
    public static func level(
        of place: OffscreenPlace, residentWorldspace: String?
    ) -> AIProcessLevel {
        var facts = AIProcessFacts()
        if let residentWorldspace, case .exterior = place.location {
            facts.cellLoaded = place.worldspace?.lowercased() == residentWorldspace.lowercased()
        }
        return AIProcessRule.level(facts) ?? .low
    }
}

/// Runs the package selector for the persistent actors no loaded cell holds.
@MainActor
public final class OffscreenSchedule {
    var runtime: ActorPackageRuntime?
    public private(set) var registered: [ReferenceKey: FormID] = [:]
    public internal(set) var steps: [ReferenceKey: OffscreenStep] = [:]
    /// The level of each listed actor at the start of the last pass.
    public internal(set) var levels: [ReferenceKey: AIProcessLevel] = [:]
    var lastUpdates: [AIProcessLevel: Double] = [:]
    /// The pass over each level's list, which goes on from its saved place next frame.
    public internal(set) var turns: [AIProcessLevel: AIProcessTurn<ReferenceKey>] = [:]
    var turnActors: [ReferenceKey: OffscreenActor] = [:]
    /// The levels of unloaded actors, in the order they share a frame's budget.
    static let budgetOrder: [AIProcessLevel] = [.middleLow, .low]
    /// The budget of the last frame, in milliseconds.
    public private(set) var lastBudget: Double = 0
    /// The procedures of each actor, and its walk.
    var runs: [ReferenceKey: OffscreenRun] = [:]
    /// The places of a loaded save in the packages of actors that have had no update yet.
    var waitingRuns: [ReferenceKey: SavedPackageRun] = [:]
    /// The actors whose walk waits for its path.
    private var wantedPaths: [ReferenceKey] = []
    let store: PackageStore?
    /// The actors `place` moved since the last frame's trees ran.
    var placed: Set<ReferenceKey> = []
    /// The unloaded mount of each unloaded rider. The rider's package moves both.
    var ridden: [ReferenceKey: ReferenceKey] = [:]
    /// The packages each quest alias gives its actor; they go before the actor's own.
    public var aliasStacks: [ReferenceKey: [PackageAliasStack]] = [:]

    public func readout(for actor: ReferenceKey) -> String? {
        steps[actor]?.readout
    }

    /// Forgets every actor, for a session that replaces this one.
    func reset() {
        for actor in registered.keys {
            unregister(actor)
        }
        runs = [:]
        waitingRuns = [:]
        steps = [:]
        levels = [:]
        lastUpdates = [:]
        turns = [:]
        turnActors = [:]
        wantedPaths = []
        placed = []
        aliasStacks = [:]
    }

    /// The registered actors on `level`.
    func count(of level: AIProcessLevel) -> Int {
        registered.keys.count { (levels[$0] ?? .low) == level }
    }

    public init(data: PackageSessionData?) {
        store = data?.store
        runtime = data.map {
            ActorPackageRuntime(store: $0.store, conditionFunctions: $0.conditionFunctions)
        }
    }

    /// The Middle-low and Low levels' update. A level's pass starts when it is due. Each
    /// actor of that level outside `residents` takes its package and its place in turn. The
    /// levels share the frame's budget, so Low gets the time that is left, and a pass that runs
    /// over goes on in the next frame.
    public func advance(
        world: any OffscreenScheduleWorld, clock: GameClock, frameSeconds: Float = 0,
        residents: Set<ReferenceKey>, context: () -> ConditionContext
    ) {
        let now = clock.totalGameSeconds
        lastBudget = AIProcessRule.budgetMilliseconds(frameSeconds: frameSeconds)
        guard runtime != nil else { return }
        beginPasses(world: world, now: now, residents: residents)
        let spent = world.offscreenStopwatch()
        let running = Self.budgetOrder.filter { turns[$0]?.isRunning == true }
        if !running.isEmpty {
            let shared = context()
            for level in running where level == running.first || spent() <= lastBudget {
                var turn = turns[level] ?? AIProcessTurn()
                turn.run(
                    actorsPerCheck: level.actorsPerCheck, budget: lastBudget, spent: spent
                ) { key in
                    guard
                        let actor = turnActors[key], !residents.contains(key),
                        choosePackage(for: actor, clock: clock, context: shared)
                    else { return }
                    runProcedures(of: actor, world: world, clock: clock, context: shared)
                }
                turns[level] = turn
            }
            if !turns.values.contains(where: \.isRunning) {
                turnActors = [:]
            }
        }
        findPaths(world: world, budget: lastBudget, spent: spent)
    }

    /// Searches the paths that walks asked for: one in each frame, and more while the budget
    /// lasts. A walk starts at the actor's next update.
    func findPaths(
        world: any OffscreenScheduleWorld, budget: Double, spent: () -> Double
    ) {
        var isFirst = true
        while !wantedPaths.isEmpty, isFirst || spent() < budget {
            let key = wantedPaths.removeFirst()
            guard let run = runs[key], let walk = run.walk, walk.path == .wanted else { continue }
            isFirst = false
            runs[key]?.walk?.path = world.offscreenPath(of: run.actor, to: walk.goal)
                .map { .points($0) } ?? .noRoute
        }
    }

    func wantPath(for actor: ReferenceKey) {
        if !wantedPaths.contains(actor) {
            wantedPaths.append(actor)
        }
    }

    /// A new game's, a rest's, or an arrival's placement: each actor takes its package for
    /// the hour and stands at that package's place at once, one in a loaded cell too.
    public func place(
        _ actors: [OffscreenActor], world: any OffscreenScheduleWorld, clock: GameClock,
        context: ConditionContext
    ) {
        guard runtime != nil else { return }
        for actor in actors where choosePackage(for: actor, clock: clock, context: context) {
            putAtPackagePlace(actor, world: world, now: clock.totalGameSeconds)
        }
    }

    /// Lists the actors of each level whose update is due and whose last pass is over.
    private func beginPasses(
        world: any OffscreenScheduleWorld, now: Double, residents: Set<ReferenceKey>
    ) {
        let timescale = world.offscreenTimescale
        let due = Self.budgetOrder.filter { level in
            turns[level]?.isRunning != true && OffscreenScheduleCore.isDue(
                now: now, last: lastUpdates[level],
                interval: level.updateSeconds(timescale: timescale) ?? 0
            )
        }
        guard !due.isEmpty else { return }
        if due.contains(.low) {
            world.respawnOffscreenActors(gameSeconds: now)
        }
        let listed = list(due, world: world, now: now, residents: residents)
        turnActors.merge(listed.map { ($0.key, $0) }) { _, new in new }
        for level in due {
            turns[level, default: AIProcessTurn()]
                .begin(listed.map(\.key).filter { (levels[$0] ?? .low) == level })
        }
    }

    /// The actors of the `due` levels, which count as updated `now`. In a skip an actor keeps
    /// the level it had.
    func list(
        _ due: [AIProcessLevel], world: any OffscreenScheduleWorld, now: Double,
        residents: Set<ReferenceKey>, keepsLevels: Bool = false
    ) -> [OffscreenActor] {
        for level in due {
            lastUpdates[level] = now
        }
        let roster = world.offscreenActors()
        let actors = roster.filter { !residents.contains($0.key) }
        forgetDeparted(present: Set(actors.map(\.key)), listed: Set(roster.map(\.key)))
        let old = keepsLevels ? levels : [:]
        levels = Dictionary(
            actors.map { ($0.key, old[$0.key] ?? world.offscreenLevel(of: $0)) }
        ) { first, _ in first }
        return actors.filter { due.contains(levels[$0.key] ?? .low) }
    }

    /// An actor that became loaded keeps its last step, for `state packages`.
    private func forgetDeparted(present: Set<ReferenceKey>, listed: Set<ReferenceKey>) {
        for actor in registered.keys where !present.contains(actor) {
            unregister(actor)
        }
        steps = steps.filter { listed.contains($0.key) }
        runs = runs.filter { listed.contains($0.key) }
    }

    /// False when the actor has no package stack.
    func register(_ actor: OffscreenActor) -> Bool {
        guard registered[actor.key] == nil else { return true }
        guard attempt({ try runtime?.register(actor: actor.key, base: actor.base) }) != nil
        else { return false }
        registered[actor.key] = actor.base
        return true
    }

    /// A mount goes where its rider goes.
    func move(_ actor: ReferenceKey, to place: OffscreenPlace, world: any OffscreenScheduleWorld) {
        world.placeOffscreenActor(actor, at: place)
        if let mount = ridden[actor] {
            world.placeOffscreenActor(mount, at: place)
        }
    }

    /// The actor became loaded. Its run stays, for the loaded actor to go on with.
    func unregister(_ actor: ReferenceKey) {
        runtime?.unregister(actor: actor)
        registered[actor] = nil
    }

    /// Registers the actor on its first turn and picks its package when one is due.
    /// False when the actor has no package stack.
    func choosePackage(
        for actor: OffscreenActor, clock: GameClock, context: ConditionContext
    ) -> Bool {
        guard register(actor) else { return false }
        runtime?.setAliasStacks(aliasStacks[actor.key] ?? [], actor: actor.key, clock: clock) {
            context
        }
        // A Low actor picks at every update, a Middle-low one by the hour rule
        // (docs/skyrim/ai/package-schedules.md#picks-at-the-other-levels).
        if levels[actor.key] == .middleLow {
            runtime?.advance(actor: actor.key, clock: clock, context: context)
        } else {
            runtime?.forceReevaluate(actor: actor.key, clock: clock, context: context)
        }
        return true
    }

    /// An actor already there stays, and one whose package names no place OpenSky can find.
    private func putAtPackagePlace(
        _ actor: OffscreenActor, world: any OffscreenScheduleWorld, now: Double
    ) {
        let package = runtime?.currentPackage(for: actor.key)
        var actor = actor
        actor.aliasQuest = runtime?.holdingQuest(for: actor.key)
        runs[actor.key]?.walk = nil
        runs[actor.key]?.updatedAt = now
        let target = package.flatMap { firstPlace(of: $0, actor: actor, world: world) }
        let isThere = target.map {
            actor.place.sharesCell(with: $0)
                && simd_distance(actor.place.point, $0.point) <= max($0.radius, 1)
        } ?? true
        if !isThere, let target {
            move(actor.key, to: target, world: world)
            runs[actor.key]?.actor.place = target
            placed.insert(actor.key)
        }
        steps[actor.key] = OffscreenStep(
            kind: isThere ? .stays : .placed, package: package?.package.formID,
            place: target, gameSeconds: now
        )
    }

    /// The first input of the package that names a place OpenSky can find: a location, or
    /// a target that is one reference, such as the seat of a sit package.
    func firstPlace(
        of package: ResolvedPackage, actor: OffscreenActor, world: any OffscreenScheduleWorld
    ) -> OffscreenPlace? {
        let values = PackageOverrideExecution(package: package).values
        for index in values.keys.sorted() {
            let location: Package.Location? = switch values[index] {
            case let .location(location)?: location
            case let .target(target)?: target.referenceLocation
            default: nil
            }
            if
                let place = location.flatMap({ world.offscreenPlace(of: $0, actor: actor) }),
                place.reference?.key != .player
            {
                return place
            }
        }
        return nil
    }
}
