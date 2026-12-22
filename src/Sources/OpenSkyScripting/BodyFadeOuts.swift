// The dead bodies that fade out before `Reset` moves them to a target
// (docs/skyrim/world/cell-reset.md#a-script-reset-of-one-actor).

public import OpenSkyFormatsESM

public struct BodyFadeOuts {
    /// The time of the game's teleport fade (docs/skyrim/camera/actor-camera-fade.md). The
    /// page on `Reset` gives no time of its own.
    static let seconds: Float = 0.5

    private struct Fade {
        var elapsed: Float = 0
        var finish: () -> Void
    }

    private var fades: [ReferenceKey: Fade] = [:]

    public init() {}

    public var isEmpty: Bool {
        fades.isEmpty
    }

    /// A body that already fades keeps its progress and takes the new end.
    public mutating func start(_ body: ReferenceKey, finish: @escaping () -> Void) {
        fades[body, default: Fade(finish: finish)].finish = finish
    }

    /// Returns what to run for each body that is gone now, or that is no longer loaded.
    public mutating func advance(
        by delta: Float, isLoaded: (ReferenceKey) -> Bool
    ) -> [() -> Void] {
        var ended: [() -> Void] = []
        for body in fades.keys.sorted() {
            fades[body]?.elapsed += max(0, delta)
            guard
                let fade = fades[body], fade.elapsed >= Self.seconds || !isLoaded(body)
            else { continue }
            fades[body] = nil
            ended.append(fade.finish)
        }
        return ended
    }

    /// How far each body has faded out, 0 to 1.
    public var amounts: [ReferenceKey: Float] {
        fades.mapValues { min($0.elapsed / Self.seconds, 1) }
    }
}
