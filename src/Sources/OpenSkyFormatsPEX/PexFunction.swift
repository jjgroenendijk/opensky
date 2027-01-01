// Papyrus function model. Names live on state entries; property accessors use
// the same nameless function body shape directly.

import Foundation

nonisolated public struct PexFunctionFlags: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let global = PexFunctionFlags(rawValue: 1 << 0)
    public static let native = PexFunctionFlags(rawValue: 1 << 1)
}

nonisolated public struct PexFunction: Equatable, Sendable {
    public let returnTypeName: String
    let documentation: String
    let userFlags: UInt32
    public let flags: PexFunctionFlags
    public let parameters: [PexTypedName]
    public let localVariables: [PexTypedName]
    public let instructions: [PexInstruction]

    public init(
        returnTypeName: String, documentation: String = "", userFlags: UInt32 = 0,
        flags: PexFunctionFlags, parameters: [PexTypedName], localVariables: [PexTypedName],
        instructions: [PexInstruction]
    ) {
        self.returnTypeName = returnTypeName
        self.documentation = documentation
        self.userFlags = userFlags
        self.flags = flags
        self.parameters = parameters
        self.localVariables = localVariables
        self.instructions = instructions
    }

    /// Whether a call that waits in `other` can go on in this function
    /// (docs/skyrim/scripting/papyrus-log.md#functions-from-a-save).
    public func runsLike(_ other: PexFunction) -> Bool {
        returnTypeName == other.returnTypeName && parameters == other.parameters
            && flags == other.flags && localVariables == other.localVariables
            && instructions == other.instructions
    }
}

nonisolated public struct PexNamedFunction: Equatable, Sendable {
    public let name: String
    public let function: PexFunction
}
