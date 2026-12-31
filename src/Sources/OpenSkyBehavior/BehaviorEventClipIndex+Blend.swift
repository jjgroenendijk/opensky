// Every clip an event plays at once, with its share of the root travel: the prediction a
// flying dragon's path builder makes (docs/skyrim/world/dragon-landing.md#candidates).

import Foundation
public import OpenSkyFormatsAnimation

/// One clip an event plays, with its share of the root travel.
nonisolated public struct BehaviorWeightedClip: Equatable, Sendable {
    /// The clip generator's name, which the project's animation data keys clips by.
    public let generatorName: String
    /// The blend weights down the tree, times each child's world-from-model weight.
    public let weight: Float
    public let playbackSpeed: Float
    public let mirrored: Bool

    public init(generatorName: String, weight: Float, playbackSpeed: Float, mirrored: Bool) {
        self.generatorName = generatorName
        self.weight = weight
        self.playbackSpeed = playbackSpeed
        self.mirrored = mirrored
    }
}

nonisolated extension BehaviorEventClipIndex {
    /// The clips `event` plays in `behaviorFile`, with blenders weighted by the graph
    /// variables in `variables`, keyed by name. Empty when no transition there names it.
    /// A sub-behavior takes events while its state is active, so its transitions answer too.
    public func weightedClips(
        forEvent event: String, behaviorFile: String, variables: [String: Float]
    ) -> [BehaviorWeightedClip] {
        weightedClips(event.lowercased(), file: behaviorFile, variables: variables, depth: 0)
    }

    private func weightedClips(
        _ event: String, file: String, variables: [String: Float], depth: Int
    ) -> [BehaviorWeightedClip] {
        guard depth < Self.maximumReferenceDepth, let events = graphEvents(file) else { return [] }
        if let target = events.targets[event]?.first {
            var walk = WeightedWalk(events: events, variables: variables)
            return walk.clips(below: target, weight: 1)
        }
        for reference in events.references {
            let found = weightedClips(
                event,
                file: reference,
                variables: variables,
                depth: depth + 1
            )
            if !found.isEmpty {
                return found
            }
        }
        return []
    }
}

nonisolated extension BehaviorEventClipIndex {
    /// One weighted descent through one behavior file.
    nonisolated private struct WeightedWalk {
        let events: BehaviorEventClipIndex.GraphEvents
        let variables: [String: Float]
        var visited: Set<HKXPointerTarget> = []

        mutating func clips(
            below target: HKXPointerTarget,
            weight: Float
        ) -> [BehaviorWeightedClip] {
            let graph = events.graph
            guard
                visited.insert(target).inserted,
                let className = graph.className(at: target),
                let object = HKBClassRegistry.decoder(for: className)?(target, graph)
            else { return [] }
            switch object {
            case let clip as HKBClipGenerator:
                guard let name = clip.node.name else { return [] }
                return [BehaviorWeightedClip(
                    generatorName: name, weight: weight, playbackSpeed: clip.playbackSpeed,
                    mirrored: clip.isMirrored
                )]
            case let machine as HKBStateMachine:
                let states = BehaviorEventClipIndex.states(of: machine, in: graph)
                let start = states.first { $0.stateId == machine.startStateId } ?? states.first
                return start?.generator.map { clips(below: $0, weight: weight) } ?? []
            case let selector as HKBManualSelectorGenerator:
                let index = selector.selectedGeneratorIndex
                guard
                    selector.generators.indices.contains(index),
                    let chosen = selector.generators[index]
                else { return [] }
                return clips(below: chosen, weight: weight)
            case let blender as HKBBlenderGenerator:
                return blended(blender, weight: weight)
            default:
                for child in object.references {
                    let found = clips(below: child.target, weight: weight)
                    if !found.isEmpty {
                        return found
                    }
                }
                return []
            }
        }

        /// Each child with a weight above 0, the way a running parametric blender weighs it.
        private mutating func blended(
            _ blender: HKBBlenderGenerator, weight: Float
        ) -> [BehaviorWeightedClip] {
            let fields = blender.blender
            let graph = events.graph
            let children = fields.children.map { child in
                child.flatMap { HKBBlenderGeneratorChild.decode(at: $0, in: graph) }
            }
            let shares = Self.shares(
                fields, positions: children.map { $0?.weight ?? .nan },
                parameter: boundParameter(of: blender) ?? fields.blendParameter
            )
            var found: [BehaviorWeightedClip] = []
            for (child, share) in zip(children, shares) where share > 0 {
                guard let child, let generator = child.generator else { continue }
                found += clips(
                    below: generator,
                    weight: weight * share * child.worldFromModelWeight
                )
            }
            return found
        }

        /// A cyclic blend counts a parameter at or past either end as the start.
        static func shares(
            _ fields: HKBBlenderFields, positions: [Float], parameter: Float
        ) -> [Float] {
            guard fields.flags & BehaviorBlenderFlag.parametricBlend != 0 else {
                let weights = positions.map { $0.isNaN ? 0 : min(max($0, 0), 1) }
                let total = weights.reduce(0, +)
                return total > 0 ? weights.map { $0 / total } : weights
            }
            let low = fields.minCyclicBlendParameter
            let high = fields.maxCyclicBlendParameter
            guard fields.flags & BehaviorBlenderFlag.isParametricBlendCyclic != 0, low < high else {
                return BehaviorParametricBlend.weights(positions: positions, parameter: parameter)
            }
            let value = parameter <= low || parameter >= high ? low : parameter
            return BehaviorParametricBlend.weights(
                positions: positions, parameter: value, cyclic: low ... high
            )
        }

        /// The value of the graph variable bound to the blender's blend parameter.
        private func boundParameter(of blender: HKBBlenderGenerator) -> Float? {
            let graph = events.graph
            guard
                let reference = blender.references.first(where: {
                    $0.field == "m_variableBindingSet"
                }),
                let set = HKBClassRegistry.decode(at: reference.target, in: graph)
                as? HKBVariableBindingSet,
                let binding = set.bindings.first(where: {
                    $0.bindingType == 0 && $0.memberPath?.lowercased()
                        .hasSuffix("blendparameter") == true
                })
            else { return nil }
            let names = graph.objects(ofClass: "hkbBehaviorGraphStringData").first.flatMap { ref in
                HKBBehaviorGraphStringData.decode(
                    at: HKXPointerTarget(
                        sectionIndex: ref.sectionIndex,
                        dataOffset: ref.dataOffset
                    ),
                    in: graph
                )
            }?.variableNames ?? []
            guard
                names.indices.contains(binding.variableIndex),
                let name = names[binding.variableIndex]
            else { return nil }
            return variables[name]
        }
    }
}

nonisolated extension HKBClipGenerator {
    /// `m_flags` 4 (docs/skyrim/animation/behavior-runtime.md#mirrored-clips).
    var isMirrored: Bool {
        flags & 0x4 != 0
    }
}
