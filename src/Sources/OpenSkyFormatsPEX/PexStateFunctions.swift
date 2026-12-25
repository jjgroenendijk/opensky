// `GotoState` and `GetState`, which the compiler writes into every root script.

import Foundation

nonisolated extension PexObject {
    /// A script that holds only `GotoState` and `GetState`, as ordinary instructions
    /// (docs/skyrim/scripting/papyrus-vm.md#gotostate).
    public static let stateFunctions = PexObject(
        name: "::StateFunctions",
        parentClassName: "",
        documentation: "",
        userFlags: 0,
        automaticStateName: "",
        variables: [],
        properties: [],
        states: [PexState(name: "", functions: [
            PexNamedFunction(name: "GotoState", function: gotoState),
            PexNamedFunction(name: "GetState", function: getState)
        ])]
    )

    private static var gotoState: PexFunction {
        function(
            returnTypeName: "None",
            parameters: [PexTypedName(name: "asNewState", typeName: "String")],
            instructions: [
                callOnSelf("OnEndState"),
                PexInstruction(
                    opcode: .assign, operands: [.identifier("::State"), .identifier("asNewState")]
                ),
                callOnSelf("OnBeginState")
            ]
        )
    }

    private static var getState: PexFunction {
        function(returnTypeName: "String", parameters: [], instructions: [
            PexInstruction(opcode: .returnValue, operands: [.identifier("::State")])
        ])
    }

    private static func callOnSelf(_ name: String) -> PexInstruction {
        PexInstruction(opcode: .callMethod, operands: [
            .identifier(name), .identifier("self"), .identifier("::NoneVar"), .integer(0)
        ])
    }

    private static func function(
        returnTypeName: String, parameters: [PexTypedName], instructions: [PexInstruction]
    ) -> PexFunction {
        PexFunction(
            returnTypeName: returnTypeName,
            documentation: "",
            userFlags: 0,
            flags: [],
            parameters: parameters,
            localVariables: [],
            instructions: instructions
        )
    }
}
