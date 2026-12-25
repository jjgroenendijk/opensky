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
    }

    private struct Fade {
        let fadesIn: Bool
        /// 0 is gone and 1 is shown in full.
        var shown: Float
        var elapsed: Float = 0
        /// A fade that a load took over: shown in full until its time is over.
        var isHeld = false

        var isDone: Bool {
            elapsed >= ObjectFades.timeLimit || (!isHeld && (fadesIn ? shown >= 1 : shown <= 0))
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
    private var waits: [Wait] = []

    public init() {}

    public var isEmpty: Bool {
        fades.isEmpty && hidden.isEmpty && waits.isEmpty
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
        if fades[object]?.fadesIn != fadesIn {
            fades[object] = Fade(fadesIn: fadesIn, shown: fades[object]?.shown ?? shown)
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
        fades[object] = Fade(fadesIn: false, shown: 1, isHeld: true)
    }

    /// Drops the fade of `object`, which is now shown in full or not there at all.
    public mutating func cancel(_ object: ReferenceKey) {
        fades[object] = nil
        hidden.remove(object)
    }

    /// Only an object that is in the view goes on with its fade.
    public mutating func advance(
        by delta: Float, drawing: (ReferenceKey) -> Drawing
    ) -> Ends {
        hidden = hidden.filter { drawing($0) != .noModel }
        var ends = Ends()
        for object in fades.keys.sorted() {
            guard var fade = fades[object] else { continue }
            fade.elapsed += max(0, delta)
            if !fade.isHeld, drawing(object) == .inView {
                let seconds = fade.fadesIn ? Self.secondsIn : Self.secondsOut
                let step = min(max(0, delta) / seconds, Self.maximumStep)
                fade.shown = min(max(fade.shown + (fade.fadesIn ? step : -step), 0), 1)
            }
            fades[object] = fade.isDone ? nil : fade
            guard fade.isDone else { continue }
            if fade.fadesIn {
                ends.shown.append(object)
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
