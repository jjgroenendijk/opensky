// What a save keeps of one behaviour graph. Every part is found again by its name, so a graph
// file that changed keeps what still fits
// (docs/skyrim/animation/idle-runtime.md#what-a-save-keeps).

import OpenSkyFormatsAnimation

nonisolated public struct BehaviorSavedGraph: Equatable, Sendable {
    /// A node by its name, lowercased, and its place among the nodes that share the name.
    public struct Node: Hashable, Sendable {
        public let name: String
        public let ordinal: Int

        public init(name: String, ordinal: Int = 0) {
            self.name = name
            self.ordinal = ordinal
        }
    }

    public struct Machine: Equatable, Sendable {
        public let node: Node
        public let currentStateId: Int
        public let previousStateId: Int
        public let hasSentExit: Bool
        /// The transition under way, then the one it interrupted, and so on.
        public let blends: [Blend]

        public init(
            node: Node, currentStateId: Int, previousStateId: Int, hasSentExit: Bool,
            blends: [Blend]
        ) {
            self.node = node
            self.currentStateId = currentStateId
            self.previousStateId = previousStateId
            self.hasSentExit = hasSentExit
            self.blends = blends
        }
    }

    /// The side of a blend that hears no events.
    public enum SilentSide: UInt8, Sendable {
        case none, from, to
    }

    public struct Blend: Equatable, Sendable {
        public var fromStateId = -1
        public var elapsed: Float = 0
        public var duration: Float = 0
        public var blendCurve = 0
        public var effectFlags = 0
        public var transitionFlags = 0
        public var priority = 0
        public var delayedStateId: Int?
        public var silent = SilentSide.none

        public init() {}
    }

    public struct Clip: Equatable, Sendable {
        public let node: Node
        public let localTime: Float
        /// `localTime` as a fraction of the clip.
        public let phase: Float
        public let playsBack: Bool
        public let cycleCount: Int

        public init(node: Node, localTime: Float, phase: Float, playsBack: Bool, cycleCount: Int) {
            self.node = node
            self.localTime = localTime
            self.phase = phase
            self.playsBack = playsBack
            self.cycleCount = cycleCount
        }
    }

    /// An event-driven modifier's flag, or the values of a limb IK or look-at modifier.
    public struct Modifier: Equatable, Sendable {
        public let node: Node
        public let isOn: Bool
        public let values: [Float]

        public init(node: Node, isOn: Bool, values: [Float]) {
            self.node = node
            self.isOn = isOn
            self.values = values
        }
    }

    public struct Variable: Equatable, Sendable {
        public let name: String
        public let value: BehaviorVariableValue

        public init(name: String, value: BehaviorVariableValue) {
            self.name = name
            self.value = value
        }
    }

    public struct Sequence: Equatable, Sendable {
        public let name: String
        public let seconds: Float

        public init(name: String, seconds: Float) {
            self.name = name
            self.seconds = seconds
        }
    }

    /// The behaviour file of a referenced graph; empty for the root.
    public var file = ""
    public var machines: [Machine] = []
    public var clips: [Clip] = []
    public var modifiers: [Modifier] = []
    /// The active references to other behaviour files.
    public var references: [Node] = []
    public var variables: [Variable] = []
    public var sequences: [Sequence] = []
    /// The running graphs of the referenced files.
    public var children: [BehaviorSavedGraph] = []

    public init() {}
}

/// The nodes of one behaviour file that a save names, in file order.
nonisolated struct BehaviorNodeNames {
    let nodes: [(target: HKXPointerTarget, node: BehaviorSavedGraph.Node)]
    private let targets: [BehaviorSavedGraph.Node: HKXPointerTarget]

    init(_ found: [(target: HKXPointerTarget, name: String)]) {
        var counts: [String: Int] = [:]
        nodes = found.map { target, name in
            let name = name.lowercased()
            defer { counts[name, default: 0] += 1 }
            return (target, BehaviorSavedGraph.Node(name: name, ordinal: counts[name] ?? 0))
        }
        targets = Dictionary(
            nodes.map { ($0.node, $0.target) }, uniquingKeysWith: { first, _ in first }
        )
    }

    func target(of node: BehaviorSavedGraph.Node) -> HKXPointerTarget? {
        targets[node]
    }
}
