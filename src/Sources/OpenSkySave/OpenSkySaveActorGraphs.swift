// AGRF chunk: the behaviour graphs of each loaded actor.
// Layout: docs/opensky/formats/save-graph-states.md.

import Foundation
import OpenSkyBehavior
import OpenSkyFormatsCore
import OpenSkyWorldInterface
import OpenSkyWorldState

nonisolated enum OpenSkySaveActorGraphs {
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        OpenSkySaveStoryWriter.writeStory(
            (SavedActorGraphs.self, OpenSkySaveFormat.ChunkTag.actorGraphs), entries, &writer
        ) { actor, payload in
            payload.writeString(actor.project)
            payload.writeUInt8(actor.motion.rawValue)
            payload.writeList(actor.graphs, write)
        }
    }

    static func decode(_ payload: Data) throws -> [SaveStoryEntry<SavedActorGraphs>] {
        try OpenSkySaveStoryDecoder.decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.actorGraphs,
            minimumSize: OpenSkySaveFormat.minimumActorGraphsEntrySize
        ) { reader in
            let project = try reader.string("AGRF project")
            let motion = try SavedGraphMotion(rawValue: reader.uint8("AGRF motion"))
            let graphs = try reader.list("AGRF graphs") { try graph(&$0, depth: 0) }
            return SavedActorGraphs(project: project, graphs: graphs, motion: motion)
        }
    }
}

// MARK: - Writing

nonisolated extension OpenSkySaveActorGraphs {
    private static func write(_ graph: BehaviorSavedGraph, _ payload: inout BinaryWriter) {
        payload.writeString(graph.file)
        payload.writeList(graph.machines, write)
        payload.writeList(graph.clips) { clip, payload in
            payload.writeNode(clip.node)
            payload.writeFloat32(clip.localTime)
            payload.writeFloat32(clip.phase)
            payload.writeUInt8(clip.playsBack ? 1 : 0)
            payload.writeInt(clip.cycleCount)
        }
        payload.writeList(graph.modifiers) { modifier, payload in
            payload.writeNode(modifier.node)
            payload.writeUInt8(modifier.isOn ? 1 : 0)
            payload.writeList(modifier.values) { $1.writeFloat32($0) }
        }
        payload.writeList(graph.references) { $1.writeNode($0) }
        payload.writeList(graph.variables, write)
        payload.writeList(graph.sequences) { sequence, payload in
            payload.writeString(sequence.name)
            payload.writeFloat32(sequence.seconds)
        }
        payload.writeList(graph.children, write)
    }

    private static func write(
        _ machine: BehaviorSavedGraph.Machine, _ payload: inout BinaryWriter
    ) {
        payload.writeNode(machine.node)
        payload.writeInt(machine.currentStateId)
        payload.writeInt(machine.previousStateId)
        payload.writeUInt8(machine.hasSentExit ? 1 : 0)
        payload.writeList(machine.blends) { blend, payload in
            payload.writeInt(blend.fromStateId)
            payload.writeFloat32(blend.elapsed)
            payload.writeFloat32(blend.duration)
            payload.writeInt(blend.blendCurve)
            payload.writeInt(blend.effectFlags)
            payload.writeInt(blend.transitionFlags)
            payload.writeInt(blend.priority)
            payload.writeUInt8(blend.silent.rawValue)
            payload.writeUInt8(blend.delayedStateId == nil ? 0 : 1)
            if let delayed = blend.delayedStateId {
                payload.writeInt(delayed)
            }
        }
    }

    private static func write(
        _ variable: BehaviorSavedGraph.Variable, _ payload: inout BinaryWriter
    ) {
        payload.writeString(variable.name)
        switch variable.value {
        case let .bool(value):
            payload.writeUInt8(0)
            payload.writeUInt8(value ? 1 : 0)
        case let .int(value):
            payload.writeUInt8(1)
            payload.writeInt(Int(value))
        case let .real(value):
            payload.writeUInt8(2)
            payload.writeFloat32(value)
        case let .quad(value):
            payload.writeUInt8(3)
            for index in 0 ..< 4 {
                payload.writeFloat32(value[index])
            }
        }
    }
}

nonisolated extension BinaryWriter {
    /// A uint16 count, then each value.
    fileprivate mutating func writeList<Value>(
        _ values: [Value], _ body: (Value, inout BinaryWriter) -> Void
    ) {
        let kept = values.prefix(Int(UInt16.max))
        writeUInt16(UInt16(kept.count))
        for value in kept {
            body(value, &self)
        }
    }

    fileprivate mutating func writeInt(_ value: Int) {
        writeUInt32(UInt32(bitPattern: Int32(clamping: value)))
    }

    fileprivate mutating func writeNode(_ node: BehaviorSavedGraph.Node) {
        writeString(node.name)
        writeUInt16(UInt16(clamping: node.ordinal))
    }
}

// MARK: - Reading

nonisolated extension OpenSkySaveActorGraphs {
    /// A graph refuses a file that is its own ancestor, so a real save stays far below this.
    private static let maximumDepth = 32

    private static func graph(
        _ reader: inout SaveReader, depth: Int
    ) throws -> BehaviorSavedGraph {
        guard depth < maximumDepth else {
            throw OpenSkySaveError.invalidValue(context: "AGRF graphs nest too deep")
        }
        var graph = BehaviorSavedGraph()
        graph.file = try reader.string("AGRF file")
        graph.machines = try reader.list("AGRF machines", machine)
        graph.clips = try reader.list("AGRF clips") { reader in
            try BehaviorSavedGraph.Clip(
                node: reader.node("AGRF clip"), localTime: reader.float32("AGRF clip time"),
                phase: reader.float32("AGRF clip phase"), playsBack: reader.bool("AGRF clip way"),
                cycleCount: reader.int("AGRF clip cycles")
            )
        }
        graph.modifiers = try reader.list("AGRF modifiers") { reader in
            try BehaviorSavedGraph.Modifier(
                node: reader.node("AGRF modifier"), isOn: reader.bool("AGRF modifier flag"),
                values: reader.list("AGRF modifier values") { try $0.float32("AGRF value") }
            )
        }
        graph.references = try reader.list("AGRF references") { try $0.node("AGRF reference") }
        graph.variables = try reader.list("AGRF variables", variable)
        graph.sequences = try reader.list("AGRF sequences") { reader in
            try BehaviorSavedGraph.Sequence(
                name: reader.string("AGRF sequence"), seconds: reader.float32("AGRF sequence time")
            )
        }
        graph.children = try reader.list("AGRF children") {
            try Self.graph(&$0, depth: depth + 1)
        }
        return graph
    }

    private static func machine(
        _ reader: inout SaveReader
    ) throws -> BehaviorSavedGraph.Machine {
        try BehaviorSavedGraph.Machine(
            node: reader.node("AGRF machine"), currentStateId: reader.int("AGRF state"),
            previousStateId: reader.int("AGRF previous state"),
            hasSentExit: reader.bool("AGRF machine exit"),
            blends: reader.list("AGRF blends", blend)
        )
    }

    private static func blend(_ reader: inout SaveReader) throws -> BehaviorSavedGraph.Blend {
        var blend = BehaviorSavedGraph.Blend()
        blend.fromStateId = try reader.int("AGRF blend source")
        blend.elapsed = try reader.float32("AGRF blend time")
        blend.duration = try reader.float32("AGRF blend duration")
        blend.blendCurve = try reader.int("AGRF blend curve")
        blend.effectFlags = try reader.int("AGRF effect flags")
        blend.transitionFlags = try reader.int("AGRF transition flags")
        blend.priority = try reader.int("AGRF priority")
        guard let silent = try BehaviorSavedGraph.SilentSide(
            rawValue: reader.uint8("AGRF silent side")
        ) else {
            throw OpenSkySaveError.invalidValue(context: "AGRF silent side is unknown")
        }
        blend.silent = silent
        blend.delayedStateId = try reader.bool("AGRF delayed")
            ? reader.int("AGRF delayed state") : nil
        return blend
    }

    private static func variable(
        _ reader: inout SaveReader
    ) throws -> BehaviorSavedGraph.Variable {
        let name = try reader.string("AGRF variable")
        let value: BehaviorVariableValue
        switch try reader.uint8("AGRF variable type") {
        case 0: value = try .bool(reader.bool("AGRF bool"))
        case 1: value = try .int(Int32(clamping: reader.int("AGRF int")))
        case 2: value = try .real(reader.float32("AGRF real"))
        case 3:
            value = try .quad(SIMD4(
                reader.float32("AGRF quad"), reader.float32("AGRF quad"),
                reader.float32("AGRF quad"), reader.float32("AGRF quad")
            ))
        default: throw OpenSkySaveError.invalidValue(context: "AGRF variable type is unknown")
        }
        return BehaviorSavedGraph.Variable(name: name, value: value)
    }
}

nonisolated extension SaveReader {
    fileprivate mutating func list<Value>(
        _ context: String, _ body: (inout SaveReader) throws -> Value
    ) throws -> [Value] {
        let count = try uint16(context)
        var values: [Value] = []
        for _ in 0 ..< count {
            try values.append(body(&self))
        }
        return values
    }

    fileprivate mutating func int(_ context: String) throws -> Int {
        try Int(Int32(bitPattern: uint32(context)))
    }

    fileprivate mutating func node(_ context: String) throws -> BehaviorSavedGraph.Node {
        try BehaviorSavedGraph.Node(name: string(context), ordinal: Int(uint16(context)))
    }
}
