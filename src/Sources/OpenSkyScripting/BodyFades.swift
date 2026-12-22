// The dead bodies that fade out before `Reset` moves them to a target, and their new bodies
// that fade in (docs/skyrim/world/cell-reset.md#a-script-reset-of-one-actor).

public import OpenSkyFormatsESM

public struct BodyFades {
    /// The length of each fade, from whatever opacity it starts at.
    static let seconds: Float = 0.5

    private struct Fade {
        /// The opacity at the start of this fade.
        var from: Float
        var elapsed: Float = 0
        /// What to do once the body is gone. Nil while a new body fades in.
        var finish: (() -> Void)?

        var opacity: Float {
            let share = min(elapsed / BodyFades.seconds, 1)
            return finish == nil ? from + (1 - from) * share : from * (1 - share)
        }
    }

    private var fades: [ReferenceKey: Fade] = [:]

    public init() {}

    public var isEmpty: Bool {
        fades.isEmpty
    }

    /// Fades `body` out from `opacity`. A body that already fades out keeps its progress and
    /// takes the new end; one that fades in turns round where it is.
    public mutating func fadeOut(
        _ body: ReferenceKey, opacity: Float, finish: @escaping () -> Void
    ) {
        if fades[body]?.finish != nil {
            fades[body]?.finish = finish
        } else {
            fades[body] = Fade(from: fades[body]?.opacity ?? opacity, finish: finish)
        }
    }

    /// Drops the end of a body that fades out and fades it in from its present opacity.
    public mutating func fadeBackIn(_ body: ReferenceKey) {
        guard let fade = fades[body], fade.finish != nil else { return }
        fades[body] = Fade(from: fade.opacity)
    }

    /// Returns what to run for each body that was gone before this update, or that is no
    /// longer loaded. The first kind then fades in, once its new body is loaded.
    public mutating func advance(
        by delta: Float, isLoaded: (ReferenceKey) -> Bool
    ) -> [() -> Void] {
        var ended: [() -> Void] = []
        for body in fades.keys.sorted() {
            guard let fade = fades[body] else { continue }
            let loaded = isLoaded(body)
            let isDone = fade.elapsed >= Self.seconds
            if let finish = fade.finish, isDone || !loaded {
                fades[body] = loaded ? Fade(from: 0) : nil
                ended.append(finish)
            } else if isDone {
                fades[body] = nil
            } else if loaded {
                fades[body]?.elapsed += max(0, delta)
            }
        }
        return ended
    }

    /// How far each body has faded out, 0 to 1.
    public var amounts: [ReferenceKey: Float] {
        fades.mapValues { 1 - $0.opacity }
    }
}
