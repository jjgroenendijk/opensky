// Plays a mesh's node controllers on one clock. Keys and paths set their node first,
// look-at turns read those results, and lag bones trail last, in world space.
// The rules: docs/opensky/rendering/nif-controllers.md#what-opensky-does-with-them.

import Foundation
import OpenSkyFormatsCore
import simd

nonisolated public struct NIFNodeAnimator: Sendable {
    public let animation: NIFNodeAnimation
    /// Seconds on the controller clock.
    public private(set) var time: Float
    public private(set) var locals: [NIFNodeTransform]
    /// Nodes that hold their pose because the camera is beyond their bone LOD distance.
    public private(set) var frozen: Set<Int> = []
    /// Each lag bone's world transform, by controller index.
    private var lagged: [Int: NIFNodeTransform] = [:]
    /// Each billboard node's local transform once turned to the camera. `locals` keeps the
    /// authored one, because modes that turn about an own axis read it.
    public private(set) var faced: [Int: NIFNodeTransform] = [:]
    /// Billboard nodes, parents before children.
    private let billboards: [Int]

    /// `time` starts the clock part way, as a mesh that loads into a running game does.
    public init(animation: NIFNodeAnimation, time: Float = 0) {
        self.animation = animation
        self.time = max(time, 0)
        locals = animation.nodes.map(\.rest)
        billboards = animation.billboardNodes
    }

    /// Turns each billboard node to `viewer`, given in the mesh's space.
    public mutating func face(_ viewer: NIFBillboard.Viewer) {
        for node in billboards {
            guard let mode = animation.nodes[node].billboardMode else { continue }
            let parent = parentTransform(of: node)
            let authored = locals[node]
            let placed = parent.composed(with: authored)
            guard let turned = NIFBillboard.turn(
                mode: mode, rotation: placed.rotation, origin: placed.translation, viewer: viewer
            ) else { continue }
            var local = authored
            local.rotation = (parent.rotation.inverse * turned.rotation).normalized
            local.scale *= turned.scale
            faced[node] = local
        }
    }

    /// Advances the clock and poses every node. `placement` is the mesh in the world;
    /// lag bones trail its motion. `cameraDistance` nil plays every bone.
    public mutating func step(
        deltaTime: Float, placement: NIFNodeTransform = .identity, cameraDistance: Float? = nil
    ) {
        time += max(deltaTime, 0)
        frozen = cameraDistance.flatMap { distance in
            animation.frozenNodes(atDistance: distance)
        } ?? []
        let controllers = animation.controllers.enumerated().filter {
            $0.element.isActive && !frozen.contains($0.element.node)
        }
        for (_, controller) in controllers {
            let at = controller.timing.controllerTime(at: time)
            switch controller.motion {
            case let .keys(channel): locals[controller.node] = pose(
                    channel,
                    at: at,
                    controller.node
                )
            case let .path(path): locals[controller.node] = pose(path, at: at, controller.node)
            case .lookAt, .lag: continue
            }
        }
        for (_, controller) in controllers {
            guard case let .lookAt(lookAt) = controller.motion else { continue }
            locals[controller.node] = pose(
                lookAt, at: controller.timing.controllerTime(at: time), controller.node
            )
        }
        for (index, controller) in controllers {
            guard case let .lag(lag) = controller.motion else { continue }
            trail(controller.node, lag, controller: index, step: (deltaTime, placement))
        }
    }

    /// Poses each node `sequence` moves at `seconds` after it started. A behaviour graph's
    /// sequence generator plays a sequence this way, before `step` runs the lag bones.
    /// A `weight` below 1 blends the sequence's pose into the pose the node already has.
    public mutating func play(_ sequence: NIFSequence, after seconds: Float, weight: Float = 1) {
        let time = sequence.keyTime(after: seconds)
        let weight = min(max(weight, 0), 1)
        for track in sequence.tracks {
            guard
                case let .node(name) = track.target, case let .transform(channel) = track.channel,
                let node = animation.nodes.firstIndex(where: {
                    $0.name?.caseInsensitiveCompare(name) == .orderedSame
                })
            else { continue }
            let posed = pose(channel, at: time, node)
            guard weight < 1 else {
                locals[node] = posed
                continue
            }
            let current = locals[node]
            locals[node] = NIFNodeTransform(
                translation: simd_mix(
                    current.translation,
                    posed.translation,
                    SIMD3(repeating: weight)
                ),
                rotation: simd_slerp(current.rotation, posed.rotation, weight),
                scale: current.scale + (posed.scale - current.scale) * weight
            )
        }
    }

    /// The node's transform in the mesh.
    public func modelTransform(of node: Int) -> NIFNodeTransform {
        var transform = faced[node] ?? locals[node]
        var parent = animation.nodes[node].parent
        var depth = 0
        while let current = parent, depth < 64 {
            transform = (faced[current] ?? locals[current]).composed(with: transform)
            parent = animation.nodes[current].parent
            depth += 1
        }
        return transform
    }

    private func parentTransform(of node: Int) -> NIFNodeTransform {
        animation.nodes[node].parent.map(modelTransform) ?? .identity
    }

    private func pose(
        _ channel: NIFTransformChannel,
        at time: Float,
        _ node: Int
    ) -> NIFNodeTransform {
        let rest = animation.nodes[node].rest
        return NIFNodeTransform(
            translation: channel.translation(at: time) ?? rest.translation,
            rotation: channel.rotation(at: time) ?? rest.rotation,
            scale: channel.scale(at: time) ?? rest.scale
        )
    }

    private func pose(_ path: NIFPath, at time: Float, _ node: Int) -> NIFNodeTransform {
        var pose = animation.nodes[node].rest
        let fraction = path.fraction(at: time)
        pose.translation = path.position(atFraction: fraction) ?? pose.translation
        if let rotation = NIFPathOrientation.rotation(of: path, atFraction: fraction) {
            pose.rotation = rotation
        }
        return pose
    }

    private func pose(_ lookAt: NIFLookAt, at time: Float, _ node: Int) -> NIFNodeTransform {
        var pose = locals[node]
        pose.translation = NIFKeySampler.vector(lookAt.translation, at: time) ?? pose.translation
        pose.scale = NIFKeySampler.float(lookAt.scale, at: time) ?? pose.scale
        guard let target = lookAt.target else { return pose }
        let parent = parentTransform(of: node)
        let goal = parent.inverse.composed(with: modelTransform(of: target)).translation
        let roll = NIFKeySampler.float(lookAt.roll, at: time) ?? 0
        let toward = goal - pose.translation
        let facing = NIFPathOrientation.facing(toward, axis: lookAt.axis, roll: roll)
        if let facing {
            pose.rotation = facing
        }
        return pose
    }

    /// Moves the lag bone's world transform toward its rest under the parent, then
    /// expresses it in the parent's space again.
    private mutating func trail(
        _ node: Int, _ lag: NIFLagBone, controller: Int,
        step: (deltaTime: Float, placement: NIFNodeTransform)
    ) {
        let (deltaTime, placement) = step
        let parent = placement.composed(with: parentTransform(of: node))
        let goal = parent.composed(with: animation.nodes[node].rest)
        let current = NIFLagBoneMotion.step(
            lagged[controller] ?? goal, toward: goal, lag, deltaTime: deltaTime
        )
        lagged[controller] = current
        locals[node] = parent.inverse.composed(with: current)
    }
}

nonisolated extension NIFNodeAnimator {
    /// A sequence of the mesh, how long it has played, and its weight.
    public struct Playing: Sendable {
        public let sequence: NIFSequence
        public let seconds: Float
        public let weight: Float

        public init(sequence: NIFSequence, seconds: Float, weight: Float) {
            self.sequence = sequence
            self.seconds = seconds
            self.weight = weight
        }

        /// The channel of the node called `name`, sampled now.
        fileprivate func channel(ofNode name: String) -> NIFTransformChannel? {
            for track in sequence.tracks {
                guard
                    case let .node(target) = track.target,
                    case let .transform(channel) = track.channel,
                    target.caseInsensitiveCompare(name) == .orderedSame
                else { continue }
                return channel
            }
            return nil
        }
    }

    /// Poses the nodes of sequences that play at once: each part of a node is the mix of the
    /// sequences that key it (docs/skyrim/animation/object-animation.md#blended-sequences).
    public mutating func play(_ playing: [Playing]) {
        for (index, node) in animation.nodes.enumerated() {
            guard let name = node.name else { continue }
            let writers = playing.compactMap { part in
                part.channel(ofNode: name).map {
                    (
                        channel: $0, time: part.sequence.keyTime(after: part.seconds),
                        weight: part.weight
                    )
                }
            }
            guard !writers.isEmpty else { continue }
            let places = writers.compactMap { writer in
                writer.channel.translation(at: writer.time).map { ($0, writer.weight) }
            }
            let turns = writers.compactMap { writer in
                writer.channel.rotation(at: writer.time).map { ($0, writer.weight) }
            }
            let scales = writers.compactMap { writer in
                writer.channel.scale(at: writer.time).map { (value: $0, weight: writer.weight) }
            }
            locals[index] = NIFNodeTransform(
                translation: Self.mix(places) ?? node.rest.translation,
                rotation: Self.mix(turns) ?? node.rest.rotation,
                scale: SequenceMix.mean(scales) ?? node.rest.scale
            )
        }
    }

    private static func mix(_ places: [(SIMD3<Float>, Float)]) -> SIMD3<Float>? {
        SequenceMix.shares(places.map(\.1)).map { shares in
            zip(places, shares).reduce(.zero) { $0 + $1.0.0 * $1.1 }
        }
    }

    /// The weighted sum of the quaternions, each turned to the side of the first.
    private static func mix(_ turns: [(simd_quatf, Float)]) -> simd_quatf? {
        guard let first = turns.first?.0, let shares = SequenceMix.shares(turns.map(\.1)) else {
            return nil
        }
        let sum = zip(turns, shares).reduce(SIMD4<Float>.zero) { sum, part in
            let turn = part.0.0.vector
            return sum + (simd_dot(turn, first.vector) < 0 ? -turn : turn) * part.1
        }
        return simd_length(sum) > 0 ? simd_quatf(vector: simd_normalize(sum)) : first
    }
}
