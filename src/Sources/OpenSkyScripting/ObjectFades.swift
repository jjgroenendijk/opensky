// The fades of `Enable(true)` and `Disable(true)`, and the calls that wait for them:
// docs/skyrim/scripting/papyrus-activation.md#enable-and-disable.

public import OpenSkyFormatsESM

public struct ObjectFades {
    static let secondsOut: Float = 2
    static let secondsIn: Float = 1.2
    /// The most of a fade that one frame adds.
    static let maximumStep: Float = 0.1
    /// After this time a fade and a waiting call end, also when the object was not drawn.
    public static let timeLimit: Float = 5

    /// What the scene shows of an object.
    public enum Drawing {
        case inView
        case outOfView
        case noModel
        /// The cell is not built with the last change yet.
        case building
    }

    /// The placed light of an object.
    public enum Light {
        case none
        case steady
        /// Flicker or pulse.
        case animated
    }

    /// The brightness of a light, which changes by the time since the start of its fade, so
    /// the fade speeds up (docs/skyrim/scripting/papyrus-activation.md#the-fade-of-a-light).
    private struct LightFade {
        var amount: Float
        var elapsed: Float = 0
        var isDone = false

        mutating func advance(by delta: Float, fadesIn: Bool) {
            elapsed += max(0, delta)
            amount = min(max(amount + (fadesIn ? elapsed : -elapsed), 0), 1)
            isDone = fadesIn ? amount >= 1 : amount <= 0
        }
    }

    private struct Fade {
        let fadesIn: Bool
        /// 0 is gone and 1 is shown in full.
        var shown: Float
        var elapsed: Float = 0
        /// A fade that a load took over: shown in full until its time is over.
        var isHeld = false
        var light: LightFade
        /// A model that is not there has nothing to fade.
        var hasModel = true

        var isDone: Bool {
            let isModelDone = !hasModel || (fadesIn ? shown >= 1 : shown <= 0)
            return elapsed >= ObjectFades.timeLimit || (!isHeld && isModelDone && light.isDone)
        }

        mutating func advance(by delta: Float, drawing: Drawing, light kind: Light) {
            elapsed += max(0, delta)
            guard !isHeld, drawing != .building else { return }
            hasModel = drawing != .noModel
            if drawing == .inView {
                let seconds = fadesIn ? ObjectFades.secondsIn : ObjectFades.secondsOut
                let step = min(max(0, delta) / seconds, ObjectFades.maximumStep)
                shown = min(max(shown + (fadesIn ? step : -step), 0), 1)
            }
            if kind == .none {
                light.isDone = true
            } else {
                light.advance(by: delta, fadesIn: fadesIn)
            }
        }
    }

    private struct Wait {
        let token: UInt64
        let object: ReferenceKey
        let fadesIn: Bool
        var elapsed: Float = 0
    }

    /// What ended in one update.
    public struct Ends: Equatable {
        /// The objects that are shown in full, and those that are gone.
        public var shown: [ReferenceKey] = []
        public var gone: [ReferenceKey] = []
        /// The waiting calls that go on.
        public var calls: [UInt64] = []
    }

    private var fades: [ReferenceKey: Fade] = [:]
    /// Objects that are gone while the scene still holds their model.
    private var hidden: Set<ReferenceKey> = []
    /// Steady lights that faded in. They keep the brightness 1 until they are made again.
    private var litInFull: Set<ReferenceKey> = []
    private var waits: [Wait] = []

    public init() {}

    public var isEmpty: Bool {
        fades.isEmpty && hidden.isEmpty && waits.isEmpty && litInFull.isEmpty
    }

    /// Whether `object` fades in, or nil when it does not fade.
    public func fadesIn(_ object: ReferenceKey) -> Bool? {
        fades[object]?.fadesIn
    }

    /// Fades `object`, which is shown by `shown` now. A running fade in the other direction
    /// ends, and the new one goes on from its share. `call` waits for the end.
    public mutating func start(
        _ object: ReferenceKey, fadesIn: Bool, from shown: Float, call: UInt64?
    ) {
        hidden.remove(object)
        litInFull.remove(object)
        if fades[object]?.fadesIn != fadesIn {
            let light = LightFade(amount: fadesIn ? fades[object]?.light.amount ?? 0 : 1)
            fades[object] = Fade(
                fadesIn: fadesIn, shown: fades[object]?.shown ?? shown, light: light
            )
        }
        if let call {
            waits.append(Wait(token: call, object: object, fadesIn: fadesIn))
        }
    }

    /// The jump of an actor's fade that has nothing left to do: a fade out starts again
    /// from full, and a fade in from nothing.
    public mutating func jumpToStart(_ actor: ReferenceKey) {
        guard let fade = fades[actor] else { return }
        if fade.fadesIn, fade.shown >= 1 {
            fades[actor]?.shown = 0
        } else if !fade.fadesIn, fade.shown <= 0 {
            fades[actor]?.shown = 1
        }
    }

    /// Goes on with a `Disable(true)` of a loaded save. The object is shown in full.
    public mutating func hold(_ object: ReferenceKey) {
        fades[object] = Fade(
            fadesIn: false, shown: 1, isHeld: true, light: LightFade(amount: 1)
        )
    }

    /// Drops the fade of `object`, which is now shown in full or not there at all.
    public mutating func cancel(_ object: ReferenceKey) {
        fades[object] = nil
        hidden.remove(object)
        litInFull.remove(object)
    }

    /// Only a model that is in the view goes on with its fade. A light always does.
    public mutating func advance(
        by delta: Float, drawing: (ReferenceKey) -> Drawing,
        light: (ReferenceKey) -> Light = { _ in .none }
    ) -> Ends {
        func isGone(_ object: ReferenceKey) -> Bool {
            drawing(object) == .noModel && light(object) == .none
        }
        hidden = hidden.filter { !isGone($0) }
        litInFull = litInFull.filter { !isGone($0) }
        var ends = Ends()
        for object in fades.keys.sorted() {
            guard var fade = fades[object] else { continue }
            fade.advance(by: delta, drawing: drawing(object), light: light(object))
            fades[object] = fade.isDone ? nil : fade
            guard fade.isDone else { continue }
            if fade.fadesIn {
                ends.shown.append(object)
                if light(object) == .steady {
                    litInFull.insert(object)
                }
            } else {
                hidden.insert(object)
                ends.gone.append(object)
            }
        }
        ends.calls = endedCalls(after: delta, ends: ends)
        return ends
    }

    /// How far each object has faded out, 0 to 1.
    public var amounts: [ReferenceKey: Float] {
        fades.mapValues { 1 - $0.shown }
            .merging(hidden.map { ($0, 1) }) { _, gone in gone }
    }

    /// The brightness of each light that does not have the one of its record. An object without
    /// a light can be in the list too.
    public var brightness: [ReferenceKey: Float] {
        fades.filter { !$0.value.isHeld }.mapValues(\.light.amount)
            .merging(hidden.map { ($0, 0) }) { _, gone in gone }
            .merging(litInFull.map { ($0, 1) }) { fading, _ in fading }
    }

    /// The calls whose fade is over. A call whose fade was cancelled ends by its time limit.
    private mutating func endedCalls(after delta: Float, ends: Ends) -> [UInt64] {
        var ended: [UInt64] = []
        waits = waits.compactMap { wait in
            var wait = wait
            wait.elapsed += max(0, delta)
            let isOver = (wait.fadesIn ? ends.shown : ends.gone).contains(wait.object)
            guard isOver || wait.elapsed >= Self.timeLimit else { return wait }
            ended.append(wait.token)
            return nil
        }
        return ended
    }
}
