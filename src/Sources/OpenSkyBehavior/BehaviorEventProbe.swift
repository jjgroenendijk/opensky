// Steps one actor behaviour graph of the install, with its sub-graphs, raises named events
// in order, and records the states each event reaches and the `iState` the graph tags.
// `openskycli hkx --raise` prints it, so a reader can check which event moves a graph
// where, such as a dragon's take-off.

import Foundation
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyGameData

nonisolated public enum BehaviorEventProbe {
    /// What the graph did after one raised event, or after the idle updates.
    public struct Step: Equatable, Sendable {
        /// Nil for the idle updates before the first event.
        public let event: String?
        /// False when the graph declares no such event.
        public let accepted: Bool
        /// The innermost active state of each running state machine.
        public let states: [String]
        public let fired: [String]
        /// The `iState` value the graph's state tagging generators publish, or nil.
        public let stateTag: Int32?
        /// The `iState_*` constants of the graph that hold `stateTag`.
        public let stateTagNames: [String]
        /// Paired clips this step first sampled, as the track prefix, `|`, and the clip.
        public var synchronizedClips: [String] = []
    }

    nonisolated public enum Failure: Error, Equatable, CustomStringConvertible {
        case notActorBehavior(String)
        case noSkeleton(String)
        case noGraph(String)

        public var description: String {
            switch self {
            case let .notActorBehavior(path): "\(path) is not in a behaviors folder"
            case let .noSkeleton(set): "no skeleton loads for \(set)"
            case let .noGraph(path): "\(path) holds no behavior graph"
            }
        }
    }

    static let timestep: Float = 1.0 / 30.0
    /// One second.
    public static let defaultUpdates = 30

    /// Runs `idleUpdates`, then each event followed by `updatesPerEvent` updates.
    /// `variables` are written before every update.
    public static func run(
        path: String,
        events: [String],
        variables: [String: Float] = [:],
        idleUpdates: Int = defaultUpdates,
        updatesPerEvent: Int = defaultUpdates,
        fileSystem: VirtualFileSystem
    ) throws -> [Step] {
        let key = path.lowercased().replacingOccurrences(of: "/", with: "\\")
        let paths = fileSystem.archiveEntries().map(\.path)
        let sets = BehaviorGapSweep.fileSets(in: paths)
        guard let set = sets.first(where: { $0.behaviors.contains(key) }) else {
            throw Failure.notActorBehavior(path)
        }
        guard
            let skeletonPath = set.skeleton,
            let data = attempt({ try fileSystem.contents(forPath: skeletonPath) }),
            let rig = attempt({ try HKASkeleton.skeletons(in: HKXFile(data: data)) })?.first
        else { throw Failure.noSkeleton(set.name) }
        let objects = try HKXObjectGraph(file: HKXFile(data: fileSystem.contents(forPath: key)))
        guard let graph = HKBBehaviorGraph.graphs(in: objects).first else {
            throw Failure.noGraph(path)
        }
        let instance = BehaviorGraphInstance(
            graph: graph, in: objects, skeleton: BehaviorSkeleton(rig),
            clips: InstallBehaviorClipSource(fileSystem: fileSystem, files: set)
        )
        instance.references = InstallBehaviorReferenceSource(fileSystem: fileSystem, rootPath: key)
        instance.activate()
        var steps = [advance(instance, event: (nil, true), idleUpdates, variables)]
        for event in events {
            let accepted = instance.raiseEvent(named: event)
            steps.append(
                advance(instance, event: (event, accepted), updatesPerEvent, variables)
            )
        }
        instance.deactivate()
        return steps
    }

    private static func advance(
        _ instance: BehaviorGraphInstance, event raised: (name: String?, accepted: Bool),
        _ updates: Int, _ variables: [String: Float]
    ) -> Step {
        let (event, accepted) = raised
        var fired: [String] = []
        let pairedBefore = Set(instance.clipPlayback.pairedClipNames)
        for _ in 0 ..< updates {
            for (name, value) in variables.sorted(by: { $0.key < $1.key }) {
                instance.setVariable(.real(value), named: name)
            }
            let result = instance.update(deltaTime: timestep)
            fired += result.firedEvents.compactMap(\.text) + result.unboundEvents
        }
        let states = instance.activeStates.map { state in
            "\(state.machineName ?? "?"): \(state.stateName ?? String(state.stateId))"
        }
        let tag = instance.stateTag?.value
        let names = instance.variables.names.compactMap(\.self).filter { name in
            name.hasPrefix("iState_") && instance.isTaggingState(name)
        }
        var step = Step(
            event: event, accepted: accepted, states: states, fired: fired,
            stateTag: tag, stateTagNames: names.sorted()
        )
        step.synchronizedClips = instance.clipPlayback.pairedClipNames
            .filter { !pairedBefore.contains($0) }
        return step
    }
}
