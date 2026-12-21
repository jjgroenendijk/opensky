// The Papyrus global data table (type 1001): the script engine's string table, script
// definitions, every script instance with its variables, references, arrays, and the
// active stacks. See docs/skyrim/formats/ess-papyrus.md.

public import Foundation
import OpenSkyFormatsCore

nonisolated public struct ESSPapyrusScript: Equatable, Sendable {
    public let name: String
    /// The parent script, empty for a script with none.
    public let parent: String
    public let members: [ESSPapyrusMember]

    public init(name: String, parent: String, members: [ESSPapyrusMember]) {
        self.name = name
        self.parent = parent
        self.members = members
    }
}

nonisolated public struct ESSPapyrusMember: Equatable, Sendable {
    public let name: String
    public let type: String

    public init(name: String, type: String) {
        self.name = name
        self.type = type
    }
}

nonisolated public struct ESSPapyrusInstance: Equatable, Sendable {
    public let id: UInt64
    public let scriptName: String
    /// The form the script is attached to.
    public let form: ESSRefID
    /// The script state the instance is in, empty for the empty state. Filled from the
    /// instance's data block, like the variables.
    public internal(set) var stateName = ""
    /// In the order the save lists them.
    public internal(set) var variables: [ESSPapyrusValue] = []

    public init(
        id: UInt64, scriptName: String, form: ESSRefID, stateName: String = "",
        variables: [ESSPapyrusValue] = []
    ) {
        self.id = id
        self.scriptName = scriptName
        self.form = form
        self.stateName = stateName
        self.variables = variables
    }
}

/// A struct-like object the VM keeps apart from scripts, such as a quest alias.
nonisolated public struct ESSPapyrusReference: Equatable, Sendable {
    let id: UInt64
    let type: String
    var variables: [ESSPapyrusValue] = []
}

nonisolated public struct ESSPapyrusArray: Equatable, Sendable {
    let id: UInt64
    let element: ESSPapyrusElementKind
    let length: Int
    var elements: [ESSPapyrusValue] = []
}

nonisolated public struct ESSPapyrusSuspendedStack: Equatable, Sendable {
    let id: UInt32
    public let scriptName: String?
}

nonisolated public struct ESSPapyrusActiveScript: Equatable, Sendable {
    public let id: UInt32
    let type: UInt8
}

nonisolated public struct ESSPapyrus: Equatable, Sendable {
    public let vmVersion: UInt16
    public let strings: [String]
    public let scripts: [ESSPapyrusScript]
    public internal(set) var instances: [ESSPapyrusInstance]
    public internal(set) var references: [ESSPapyrusReference]
    public internal(set) var arrays: [ESSPapyrusArray]
    /// Running and suspended stacks. OpenSky's VM cannot take them over.
    public let activeScripts: [ESSPapyrusActiveScript]
    /// The script each active stack runs, by stack id, where its frames were read.
    public internal(set) var activeScriptNames: [UInt32: String] = [:]
    /// Suspended stacks, both lists, with the script each one calls where it is named.
    public internal(set) var suspendedStacks: [ESSPapyrusSuspendedStack] = []
    /// How far the data after the variables was read: the stacks and the table's second
    /// part. Everything before it is complete.
    public internal(set) var stackStatus = ESSDecodeStatus.complete
    /// Bytes per object and array id, 4 or 8.
    public let idWidth: Int
    /// Bytes per string index, 2 or 4.
    public let stringWidth: Int

    /// Tries each known set of field widths and keeps the first that reads cleanly. When
    /// none does, the error is the one of the most likely widths.
    public init(data: Data) throws(ESSError) {
        var header = ESSReader(data)
        let candidates = try ESSPapyrusWidths.candidates(
            vmVersion: header.uint16("papyrus header")
        )
        do throws(ESSError) {
            self = try Self(data: data, widths: candidates[0])
        } catch {
            for widths in candidates.dropFirst() {
                if let papyrus = attempt({ try Self(data: data, widths: widths) }) {
                    self = papyrus
                    return
                }
            }
            throw error
        }
    }

    init(data: Data, widths: ESSPapyrusWidths) throws(ESSError) {
        var reader = ESSReader(data)
        vmVersion = try reader.uint16("papyrus header")
        let stringCount = widths.string == 4
            ? try reader.count32("papyrus strings", minimumElementSize: 2)
            : try Int(reader.uint16("papyrus string count"))
        var strings: [String] = []
        for _ in 0 ..< stringCount {
            try strings.append(reader.wstring("papyrus string"))
        }
        self.strings = strings
        idWidth = widths.id
        stringWidth = widths.string
        let context = ESSPapyrusContext(strings: strings, widths: widths)
        scripts = try Self.readScripts(&reader, context)
        instances = try Self.readInstances(&reader, context)
        references = try Self.readReferences(&reader, context)
        arrays = try Self.readArrayInfo(&reader, context)
        _ = try reader.uint32("papyrus next active id")
        activeScripts = try Self.readActiveScripts(&reader)
        try readData(&reader, context)
        stackStatus = Self.readStacks(&reader, context, into: &self)
    }

    func instances(on form: ESSRefID) -> [ESSPapyrusInstance] {
        instances.filter { $0.form == form }
    }

    public func script(named name: String) -> ESSPapyrusScript? {
        let key = name.lowercased()
        return scripts.first { $0.name.lowercased() == key }
    }

    private static func readScripts(
        _ reader: inout ESSReader, _ context: ESSPapyrusContext
    ) throws(ESSError) -> [ESSPapyrusScript] {
        let count = try reader.count32("papyrus scripts", minimumElementSize: 8)
        var scripts: [ESSPapyrusScript] = []
        for _ in 0 ..< count {
            let name = try context.string(&reader, "script name")
            let parent = try context.string(&reader, "script parent")
            let memberCount = try reader.count32("script members", minimumElementSize: 4)
            var members: [ESSPapyrusMember] = []
            for _ in 0 ..< memberCount {
                try members.append(ESSPapyrusMember(
                    name: context.string(&reader, "member name"),
                    type: context.string(&reader, "member type")
                ))
            }
            scripts.append(ESSPapyrusScript(name: name, parent: parent, members: members))
        }
        return scripts
    }

    private static func readInstances(
        _ reader: inout ESSReader, _ context: ESSPapyrusContext
    ) throws(ESSError) -> [ESSPapyrusInstance] {
        let count = try reader.count32("script instances", minimumElementSize: 12)
        var instances: [ESSPapyrusInstance] = []
        for _ in 0 ..< count {
            let id = try context.id(&reader, "script instance id")
            let name = try context.string(&reader, "script instance name")
            try reader.skip(4, "script instance")
            let form = try reader.refID("script instance form")
            _ = try reader.uint8("script instance")
            instances.append(ESSPapyrusInstance(id: id, scriptName: name, form: form))
        }
        return instances
    }

    private static func readReferences(
        _ reader: inout ESSReader, _ context: ESSPapyrusContext
    ) throws(ESSError) -> [ESSPapyrusReference] {
        let count = try reader.count32("papyrus references", minimumElementSize: 6)
        var references: [ESSPapyrusReference] = []
        for _ in 0 ..< count {
            try references.append(ESSPapyrusReference(
                id: context.id(&reader, "reference id"),
                type: context.string(&reader, "reference type")
            ))
        }
        return references
    }

    private static func readArrayInfo(
        _ reader: inout ESSReader, _ context: ESSPapyrusContext
    ) throws(ESSError) -> [ESSPapyrusArray] {
        let count = try reader.count32("papyrus arrays", minimumElementSize: 9)
        var arrays: [ESSPapyrusArray] = []
        for _ in 0 ..< count {
            let id = try context.id(&reader, "array id")
            let rawType = try reader.uint8("array type")
            guard let element = ESSPapyrusElementKind(rawValue: rawType) else {
                throw .invalidValue(context: "array element type \(rawType)")
            }
            if element == .object {
                _ = try context.string(&reader, "array object type")
            }
            let length = try reader.count32("array length", minimumElementSize: 0)
            arrays.append(ESSPapyrusArray(id: id, element: element, length: length))
        }
        return arrays
    }

    private static func readActiveScripts(
        _ reader: inout ESSReader
    ) throws(ESSError) -> [ESSPapyrusActiveScript] {
        let count = try reader.count32("active scripts", minimumElementSize: 5)
        var scripts: [ESSPapyrusActiveScript] = []
        for _ in 0 ..< count {
            try scripts.append(ESSPapyrusActiveScript(
                id: reader.uint32("active script id"), type: reader.uint8("active script type")
            ))
        }
        return scripts
    }

    /// Variable blocks, in the same order as the instance, reference, and array lists.
    private mutating func readData(
        _ reader: inout ESSReader, _ context: ESSPapyrusContext
    ) throws(ESSError) {
        for index in instances.indices {
            let data = try Self.readObjectData(
                &reader, context, expectedID: instances[index].id, "script data"
            )
            instances[index].stateName = data.stateName
            instances[index].variables = data.variables
        }
        for index in references.indices {
            references[index].variables = try Self.readObjectData(
                &reader, context, expectedID: references[index].id, "reference data"
            ).variables
        }
        for index in arrays.indices {
            guard try context.id(&reader, "array data id") == arrays[index].id else {
                throw .invalidValue(context: "array data out of order at \(index)")
            }
            arrays[index].elements = try context.values(&reader, count: arrays[index].length)
        }
    }

    private static func readObjectData(
        _ reader: inout ESSReader, _ context: ESSPapyrusContext, expectedID: UInt64,
        _ label: String
    ) throws(ESSError) -> (stateName: String, variables: [ESSPapyrusValue]) {
        guard try context.id(&reader, "\(label) id") == expectedID else {
            throw .invalidValue(context: "\(label) out of order")
        }
        let flag = try reader.uint8("\(label) flag")
        let stateName = try context.string(&reader, "\(label) state")
        try reader.skip(flag & 0x04 != 0 ? 8 : 4, label)
        let count = try reader.count32("\(label) members", minimumElementSize: 5)
        return try (stateName, context.values(&reader, count: count))
    }
}
