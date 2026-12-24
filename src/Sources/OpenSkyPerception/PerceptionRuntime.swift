// The perception pass: who looks at whom, and at what cost. Three named bounds:
// `maximumPairs` (nearest win; `droppedPairCount` counts the rest),
// `pairsPerStep` round-robin, and `maximumStepsPerAdvance`. The roster is sorted
// by `ReferenceKey`, so runs are deterministic. See docs/skyrim/ai/detection.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd

@MainActor
public final class PerceptionRuntime {
    /// Step the pass advances on, matching the combat loop's and the
    /// actor-value runtime's so one frame drives all three the same way. 1/60 s.
    public static let fixedStepSeconds: Float = 1.0 / 60

    /// Most whole steps one `advance(by:)` runs, so a multi-second stall cannot
    /// spend a minute of watching in a single frame.
    public static let maximumStepsPerAdvance = 8

    /// Most pairs tracked at once. Eight movers is `NPCMovementRuntime`'s named
    /// crowd cap and a handful of targets is all 16.6 produces, so 64 leaves
    /// room above anything the milestone creates while still bounding the work.
    static let maximumPairs = 64

    /// Pairs re-evaluated per fixed step. At the cap this spreads a full sweep
    /// over eight steps, or about an eighth of a second — far below the
    /// 1 second after which the game checks a pair again.
    static let pairsPerStep = 8

    public let settings: DetectionSettings
    public let stealthPoints: StealthPointSettings
    /// Each target's stealth points.
    var pools: [ReferenceKey: StealthPointPool] = [:]
    /// What the hostile observers of each target remember of it.
    var tracks: [ReferenceKey: CombatTargetTrack] = [:]
    /// Pairs whose observer has the target detected through the pool.
    var detectedPairs: Set<DetectionPairKey> = []
    /// Each target's last sound event.
    var soundEvents: [ReferenceKey: HeardSoundEvent] = [:]

    /// Every tracked pair's state, keyed by the pair.
    public internal(set) var pairs: [DetectionPairKey: DetectionPairState] = [:]
    /// The observers the last roster refresh found, in evaluation order.
    public private(set) var observers: [PerceptionObserver] = []
    /// The targets the last roster refresh found, in evaluation order.
    public private(set) var targets: [PerceptionTarget] = []
    /// Pairs the cap dropped at the last roster refresh.
    public private(set) var droppedPairCount = 0
    /// Line-of-sight rays cast since construction, cumulative. The pass's cost
    /// in the one unit that matters.
    public internal(set) var lineOfSightQueryCount = 0
    /// Whole fixed steps run since construction.
    private(set) var stepCount = 0
    var records = DetectionRecords()
    public internal(set) var sneakEye = SneakEye()

    private(set) weak var world: (any PerceptionWorld)?
    private var accumulator: Double = 0
    /// The roster in key order, kept between frames while its members stay.
    private var observerOrder = ReferenceKeyOrder()
    private var targetOrder = ReferenceKeyOrder()
    /// Evaluation order. It is rebuilt only when the roster's members change, or
    /// when the cap applies and the nearest pairs can change.
    var order: [DetectionPairKey] = []
    /// The roster keys `order` was built from.
    private var orderRoster: (observers: [ReferenceKey], targets: [ReferenceKey])?
    /// The NPC-target pairs the session asked for at the last refresh.
    private var actorPairs: Set<DetectionPairKey> = []
    /// The roster by key, built once per frame for every step of that frame.
    var observerIndex: [ReferenceKey: PerceptionObserver] = [:]
    var targetIndex: [ReferenceKey: PerceptionTarget] = [:]
    /// Where the next slice starts in `order`.
    private var cursor = 0
    /// Step index each pair was last advanced at, so a sliced evaluation knows
    /// how much simulated time to charge it.
    private var lastEvaluatedStep: [DetectionPairKey: Int] = [:]
    /// The observers whose pairs the next step checks before its slice.
    private var askedObservers: Set<ReferenceKey> = []
    /// The step until which a revealed pair keeps its value.
    var revealedUntil: [DetectionPairKey: Int] = [:]

    /// The value of a pair whose observer is told of its target.
    static let revealedValue: Float = 100
    /// A pair's value stays this long before the next check of it.
    static let revealedSeconds: Float = 1

    public init(
        settings: DetectionSettings,
        stealthPoints: StealthPointSettings = .vanilla,
        world: (any PerceptionWorld)? = nil
    ) {
        self.settings = settings
        self.stealthPoints = stealthPoints
        self.world = world
    }

    // MARK: - Reading

    /// `observer`'s regard for `target`, unaware when the pair is not tracked.
    public func state(observer: ReferenceKey, target: ReferenceKey) -> DetectionPairState {
        pairs[DetectionPairKey(observer: observer, target: target)] ?? .unaware
    }

    /// Every observer that has `target` detected for combat, in ascending order.
    public func observersDetecting(_ target: ReferenceKey) -> [ReferenceKey] {
        pairs
            .filter { $0.key.target == target && $0.value.state == .detected }
            .map(\.key.observer)
            .sorted()
    }

    public func observersWitnessing(_ target: ReferenceKey) -> [ReferenceKey] {
        pairs
            .filter { $0.key.target == target && $0.value.isDetected }
            .map(\.key.observer)
            .sorted()
    }

    // MARK: - Frames

    /// Checks every pair of `observer` in the next step, as after a reset of its stored
    /// reactions (docs/skyrim/ai/hostility.md).
    public func detectAgain(_ observer: ReferenceKey) {
        askedObservers.insert(observer)
        revealedUntil = revealedUntil.filter { $0.key.observer != observer }
    }

    /// Advances perception by a wall delta, running whole fixed steps only. A zero,
    /// negative, or non-finite delta runs nothing.
    /// - Returns: how many whole steps ran.
    @discardableResult
    public func advance(by delta: Float) -> Int {
        guard delta.isFinite, delta > 0, let world else { return 0 }
        accumulator += Double(delta)
        guard accumulator >= Double(Self.fixedStepSeconds) else { return 0 }
        // Once per frame, not once per step: the roster is a pass over resident
        // actors and re-collecting it eight times would cost eight times as much
        // for a world that moved by a fraction of a step.
        refreshRoster(world: world)
        noteCastingSounds()
        var steps = 0
        while accumulator >= Double(Self.fixedStepSeconds), steps < Self.maximumStepsPerAdvance {
            accumulator -= Double(Self.fixedStepSeconds)
            step(world: world)
            steps += 1
        }
        accumulator = min(
            accumulator,
            Double(Self.fixedStepSeconds) * Double(Self.maximumStepsPerAdvance)
        )
        return steps
    }

    /// Forgets every tracked pair and every counter.
    func reset() {
        pairs = [:]
        pools = [:]
        tracks = [:]
        detectedPairs = []
        soundEvents = [:]
        observers = []
        targets = []
        order = []
        orderRoster = nil
        actorPairs = []
        observerIndex = [:]
        targetIndex = [:]
        lastEvaluatedStep = [:]
        askedObservers = []
        revealedUntil = [:]
        records = DetectionRecords()
        sneakEye = SneakEye()
        droppedPairCount = 0
        lineOfSightQueryCount = 0
        stepCount = 0
        cursor = 0
        accumulator = 0
    }

    // MARK: - Private

    /// Collects observers and targets with their current positions. The pair order
    /// stays while the same actors are present and every pair fits under the cap.
    private func refreshRoster(world: any PerceptionWorld) {
        observers = observerOrder.sorted(world.perceptionObservers(), by: \.key)
        targets = targetOrder.sorted(world.perceptionTargets(), by: \.key)
        observerIndex = Dictionary(observers.map { ($0.key, $0) }) { first, _ in first }
        targetIndex = Dictionary(targets.map { ($0.key, $0) }) { first, _ in first }
        let roster = (observers: observers.map(\.key), targets: targets.map(\.key))
        dropOldRecords()
        let asked = Set(world.perceptionActorPairs()).union(records.asked.keys)
        if
            droppedPairCount == 0,
            let orderRoster,
            orderRoster.observers == roster.observers,
            orderRoster.targets == roster.targets,
            asked == actorPairs
        {
            return
        }
        orderRoster = roster
        actorPairs = asked
        rebuildOrder()
    }

    /// Builds the capped pair order and drops the state of every pair outside it. A pair
    /// with an NPC target is tracked only when the session asked for it.
    private func rebuildOrder() {
        var candidates: [(key: DetectionPairKey, rank: (Int, Float))] = []
        for observer in observers {
            for target in targets where target.key != observer.key {
                let key = DetectionPairKey(observer: observer.key, target: target.key)
                let isPlayer = target.key == .player
                guard isPlayer || actorPairs.contains(key) else { continue }
                candidates.append((
                    key,
                    (isPlayer ? 0 : 1, PerceptionSight.distance(observer: observer, target: target))
                ))
            }
        }
        // Past the cap the player's pairs win, then the nearest, then back to key order so
        // evaluation stays stable while actors move: a slice cursor over a distance-sorted
        // list would re-slice differently every frame.
        droppedPairCount = max(0, candidates.count - Self.maximumPairs)
        if droppedPairCount == 0 {
            order = candidates.map(\.key).sorted()
        } else {
            candidates.sort { ($0.rank.0, $0.rank.1, $0.key) < ($1.rank.0, $1.rank.1, $1.key) }
            order = candidates.prefix(Self.maximumPairs).map(\.key).sorted()
        }
        let live = Set(order)
        pairs = pairs.filter { live.contains($0.key) }
        lastEvaluatedStep = lastEvaluatedStep.filter { live.contains($0.key) }
        detectedPairs = detectedPairs.filter { live.contains($0) }
        revealedUntil = revealedUntil.filter { live.contains($0.key) }
        if cursor >= order.count {
            cursor = 0
        }
    }

    /// One fixed step: advance the next slice of pairs.
    private func step(world: any PerceptionWorld) {
        stepCount += 1
        guard !order.isEmpty else { return }
        checkAskedObservers(world: world)
        let count = min(Self.pairsPerStep, order.count)
        for offset in 0 ..< count {
            check(order[(cursor + offset) % order.count], world: world)
        }
        cursor = (cursor + count) % order.count
        ageSoundEvents()
        updateStealthPoints(world: world)
    }

    private func checkAskedObservers(world: any PerceptionWorld) {
        guard !askedObservers.isEmpty else { return }
        let asked = askedObservers
        askedObservers = []
        for key in order where asked.contains(key.observer) {
            check(key, world: world)
        }
    }

    /// Checks one pair, at most once a step.
    private func check(_ key: DetectionPairKey, world: any PerceptionWorld) {
        guard
            lastEvaluatedStep[key] != stepCount,
            stepCount >= revealedUntil[key] ?? 0,
            let observer = observerIndex[key.observer],
            let target = targetIndex[key.target]
        else { return }
        evaluate(key: key, observer: observer, target: target, world: world)
    }

    /// One pair, advanced by the simulated time since it was last looked at.
    private func evaluate(
        key: DetectionPairKey,
        observer: PerceptionObserver,
        target: PerceptionTarget,
        world: any PerceptionWorld
    ) {
        let previous = pairs[key] ?? .unaware
        let elapsedSteps = lastEvaluatedStep[key].map { stepCount - $0 } ?? 1
        // A share of the range works as a longer distance in the same formula.
        let distance = PerceptionSight.distance(observer: observer, target: target)
            / DetectionEventRule.rangeShare(observer: observer, target: target.key)
        let seenPoint = sightPoint(of: target, from: observer, distance: distance, world: world)
        var inputs = DetectionInputs(
            distance: distance,
            hasLineOfSight: seenPoint != nil,
            isInViewCone: PerceptionSight.isInViewCone(
                observer: observer, target: target, cosine: settings.viewConeCosine
            ),
            isExterior: observer.isExterior,
            isSneaking: target.isSneaking,
            gait: target.gait,
            traits: target.traits,
            noticerSkill: observer.sneakSkill
        )
        inputs.observer = Self.observerState(observer, judging: target)
        inputs.isPlayerTarget = target.key == .player
        pairs[key] = previous.checked(
            inputs: inputs,
            targetPosition: target.feet,
            after: Float(elapsedSteps) * Self.fixedStepSeconds,
            settings: settings
        )
        pairs[key]?.sightPoint = seenPoint
        lastEvaluatedStep[key] = stepCount
        checkSoundEvent(key: key, observer: observer, target: target, inputs: inputs)
        store(pairs[key], for: key)
    }

    /// The first body point the observer has a clear line to. The rays are the expensive
    /// half, so a target past the range costs none.
    private func sightPoint(
        of target: PerceptionTarget, from observer: PerceptionObserver, distance: Float,
        world: any PerceptionWorld
    ) -> ActorBodyPoint? {
        // The range of a sight line is shorter to the sides and behind the observer.
        let share = PerceptionSight.sightRangeShare(
            degreesOffFacing: PerceptionSight.degreesOffFacing(observer: observer, target: target),
            isExterior: observer.isExterior
        )
        let reach = DetectionFormula.maximumDistance(
            settings: settings, isExterior: observer.isExterior, isFlying: observer.isFlying
        ) * share
        guard distance < reach else { return nil }
        let isFull = target.key == .player || observer.key == .player
            || observer.combatTarget == target.key
        return ActorBodyPoints.sweep(isFull: isFull).first { point in
            lineOfSightQueryCount += 1
            return world.perceptionHasLineOfSight(from: observer.eye, to: target.body[point])
        }
    }

    private static func observerState(
        _ observer: PerceptionObserver, judging target: PerceptionTarget
    ) -> DetectionObserverState {
        var state = DetectionObserverState(
            isAlert: observer.combatTarget != nil,
            isSleeping: observer.isSleeping,
            isFlying: observer.isFlying,
            blindness: observer.blindness,
            isFightingAnother: observer.combatTarget.map { $0 != target.key } ?? false
        )
        state.hasNightEye = observer.hasNightEye
        state.ambush = observer.ambush.map { $0.contains(target.feet) ? .target : .other }
        return state
    }
}

extension PerceptionRuntime: DetectionObserving {}
