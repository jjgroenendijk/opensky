// A clip that something keeps loaded: a generator that plays it, or a set that asked for it
// ahead. The source frees a clip some frames after the last holder let go
// (docs/skyrim/animation/clip-loading.md#load-and-release).

nonisolated public final class BehaviorClipHold {
    public enum State {
        case loading
        case loaded(any BehaviorClip)
        /// The file is missing or broken, or the character does not list the clip.
        case missing
    }

    public internal(set) var state: State

    public init(_ state: State) {
        self.state = state
    }

    public var clip: (any BehaviorClip)? {
        guard case let .loaded(clip) = state else { return nil }
        return clip
    }

    public var isLoading: Bool {
        guard case .loading = state else { return false }
        return true
    }

    var isMissing: Bool {
        guard case .missing = state else { return false }
        return true
    }
}

/// Clips kept loaded together, asked for before they play.
nonisolated public struct BehaviorClipSet {
    private let holds: [BehaviorClipHold]

    public init(_ holds: [BehaviorClipHold] = []) {
        self.holds = holds
    }

    public var isEmpty: Bool {
        holds.isEmpty
    }

    /// True when no clip is still loading. A missing file does not hold the set back.
    public var isReady: Bool {
        holds.allSatisfy { !$0.isLoading }
    }
}
