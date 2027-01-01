// The line-of-sight registrations of `RegisterForLOS`, `RegisterForSingleLOSGain`, and
// `RegisterForSingleLOSLost`, and the events the checks of one frame produce. Pure: the
// bridge answers whether a viewer sees a target. See
// docs/skyrim/scripting/papyrus-registrations.md#line-of-sight.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyScriptingInterface
import simd

nonisolated public struct LineOfSightWatch: Equatable, Sendable {
    public typealias Mode = PapyrusSavedRegistration.SightMode

    public struct Pair: Hashable, Comparable, Sendable {
        public let viewer: ReferenceKey
        public let target: ReferenceKey

        public static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.viewer, lhs.target) < (rhs.viewer, rhs.target)
        }
    }

    public struct Event: Equatable, Sendable {
        public let instance: PapyrusInstanceKey
        public let pair: Pair
        public let gained: Bool
    }

    /// What one look at a pair gave.
    public enum Answer: Equatable, Sendable {
        /// The pair cannot be checked now, and its state stays.
        case unavailable
        /// Not seen, found without a real check.
        case refused
        /// A real check. It ends the frame's work.
        case checked(Bool)
    }

    struct Entry: Equatable, Sendable {
        var instance: PapyrusInstanceKey
        let pair: Pair
        var mode: Mode
        /// Nil until the first check, so `both` reports the state it starts in.
        var sees: Bool?
    }

    /// The list that goes round.
    private var entries: [Entry] = []
    /// Where the next frame starts.
    private var next = 0

    public init() {}

    public var isEmpty: Bool {
        entries.isEmpty
    }

    /// Every entry, from the one the next frame starts with.
    var entriesInTurn: [Entry] {
        Array(entries[next...] + entries[..<next])
    }

    /// Whether a script of `reference` registered, or a registration watches it.
    func names(_ reference: ReferenceKey) -> Bool {
        entries.contains {
            $0.instance.reference == reference
                || $0.pair.viewer == reference || $0.pair.target == reference
        }
    }

    /// The same receiver and pair again replaces only the mode.
    mutating func register(_ instance: PapyrusInstanceKey, _ pair: Pair, mode: Mode) {
        if let index = entries.firstIndex(where: { $0.instance == instance && $0.pair == pair }) {
            entries[index].mode = mode
        } else {
            entries.append(Entry(instance: instance, pair: pair, mode: mode))
        }
    }

    /// Puts a saved entry back with its last state.
    mutating func restore(_ entry: Entry) {
        unregister(entry.instance, entry.pair)
        entries.append(entry)
    }

    public mutating func unregister(_ instance: PapyrusInstanceKey, _ pair: Pair) {
        remove { $0.instance == instance && $0.pair == pair }
    }

    mutating func unregisterAll(_ instance: PapyrusInstanceKey) {
        remove { $0.instance == instance }
    }

    /// The registrations of `old` belong to `new` from now on.
    mutating func move(_ old: PapyrusInstanceKey, to new: PapyrusInstanceKey) {
        for index in entries.indices where entries[index].instance == old {
            entries[index].instance = new
        }
    }

    private mutating func remove(where isGone: (Entry) -> Bool) {
        let before = entries[..<next].count(where: isGone)
        entries.removeAll(where: isGone)
        next = entries.isEmpty ? 0 : (next - before) % entries.count
    }

    /// One frame: goes round the list from where the last frame stopped, up to one real
    /// check or one full pass. Instances `isLive` rejects lose their registrations.
    public mutating func step(
        isLive: (PapyrusInstanceKey) -> Bool,
        look: (Pair) -> Answer
    ) -> [Event] {
        remove { !isLive($0.instance) }
        var events: [Event] = []
        for _ in entries.indices {
            let entry = entries[next]
            let answer = look(entry.pair)
            var hasEnded = false
            if let sees = answer.sees {
                let changed = entry.sees != sees
                entries[next].sees = sees
                hasEnded = entry.mode.ends(seeing: sees)
                if hasEnded || entry.mode == .both && changed {
                    events.append(Event(instance: entry.instance, pair: entry.pair, gained: sees))
                }
            }
            if hasEnded {
                entries.remove(at: next)
            } else {
                next += 1
            }
            next = next < entries.count ? next : 0
            if case .checked = answer {
                break
            }
        }
        return events
    }
}

nonisolated extension LineOfSightWatch.Answer {
    var sees: Bool? {
        switch self {
        case .unavailable: nil
        case .refused: false
        case let .checked(sees): sees
        }
    }
}

nonisolated extension PapyrusSavedRegistration.SightMode {
    /// A single registration ends at the first check that finds its state.
    fileprivate func ends(seeing sees: Bool) -> Bool {
        switch self {
        case .both: false
        case .singleGain: sees
        case .singleLost: !sees
        }
    }
}

nonisolated extension LineOfSightWatch {
    /// The shares of the target's height the rays go to, in their order.
    public static let rayHeights: [Float] = [0.75, 0.5, 0.25]

    /// The camera's view, for the player as viewer: its axes and the tangents of half the
    /// field of view across and up.
    public struct View: Equatable, Sendable {
        public let forward: SIMD3<Float>
        public let right: SIMD3<Float>
        public let up: SIMD3<Float>
        public let tanHalfWidth: Float
        public let tanHalfHeight: Float

        public init(
            forward: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>,
            tanHalfWidth: Float, tanHalfHeight: Float
        ) {
            self.forward = forward
            self.right = right
            self.up = up
            self.tanHalfWidth = tanHalfWidth
            self.tanHalfHeight = tanHalfHeight
        }

        /// Whether a ball touches the view. `offset` goes from the eye to its centre.
        public func touches(ballAt offset: SIMD3<Float>, radius: Float) -> Bool {
            let depth = simd_dot(offset, forward)
            return depth >= -radius
                && isInside(simd_dot(offset, right), depth, tanHalfWidth, radius)
                && isInside(simd_dot(offset, up), depth, tanHalfHeight, radius)
        }

        /// The distance to the nearer of two side planes is at most `radius`.
        private func isInside(
            _ sideways: Float, _ depth: Float, _ tangent: Float, _ radius: Float
        ) -> Bool {
            abs(sideways) - depth * tangent <= radius * (1 + tangent * tangent).squareRoot()
        }
    }
}
