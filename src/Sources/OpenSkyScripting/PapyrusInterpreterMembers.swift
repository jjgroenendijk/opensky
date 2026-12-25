// PEX property access opcodes.

import Foundation
import OpenSkyFormatsPEX
import OpenSkyScriptingInterface

extension PapyrusRuntime.Interpreter {
    func memberOp(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow? {
        switch instruction.opcode {
        case .propertyGet:
            try propertyGet(instruction, frame: frame)
        case .propertySet:
            try propertySet(instruction, frame: frame)
        default:
            nil
        }
    }

    private func propertyGet(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow {
        let operands = try requireOperands(3, instruction: instruction)
        let propertyName = try propertyName(operands[0])
        if
            let flow = try instancelessAccess(
                propertyName, receiver: operands[1], access: (nil, operands[2]),
                frame: frame
            )
        {
            return flow
        }
        guard
            let instance = try propertyInstance(
                operands[1], property: propertyName, frame: frame
            )
        else {
            return try skipCallOnNone(propertyName, destination: operands[2], frame: frame)
        }
        guard let resolved = try resolveProperty(propertyName, instance: instance) else {
            throw .missingProperty(
                instruction: instructionIndex,
                script: instance.rootScriptName,
                property: propertyName
            )
        }
        if resolved.property.flags.contains(.automatic) {
            guard
                let variableName = resolved.property.automaticVariableName,
                let value = instance.value(
                    named: variableName,
                    declaredBy: resolved.script.name
                )
            else {
                throw .invalidOperand(
                    instruction: instructionIndex,
                    detail: "automatic property \(propertyName) has no backing variable"
                )
            }
            try write(value, to: operands[2], frame: frame)
            return .next
        }
        guard let getter = propertyHandler(of: resolved, writing: false) else {
            throw .missingProperty(
                instruction: instructionIndex,
                script: resolved.script.name,
                property: propertyName
            )
        }
        try pushFrame(
            getter,
            instanceHandle: instance.handle,
            arguments: [],
            completion: .assign(operands[2])
        )
        return .next
    }

    private func propertySet(
        _ instruction: PexInstruction,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow {
        let operands = try requireOperands(3, instruction: instruction)
        let propertyName = try propertyName(operands[0])
        let value = try read(operands[2], frame: frame)
        if
            let flow = try instancelessAccess(
                propertyName, receiver: operands[1],
                access: (value, .identifier("::NoneVar")), frame: frame
            )
        {
            return flow
        }
        guard
            let instance = try propertyInstance(
                operands[1], property: propertyName, frame: frame
            )
        else {
            return try skipCallOnNone(propertyName, destination: .null, frame: frame)
        }
        guard let resolved = try resolveProperty(propertyName, instance: instance) else {
            throw .missingProperty(
                instruction: instructionIndex,
                script: instance.rootScriptName,
                property: propertyName
            )
        }
        if resolved.property.flags.contains(.automatic) {
            try setAutomatic(resolved, of: instance, to: value)
            return .next
        }
        guard let setter = propertyHandler(of: resolved, writing: true) else {
            throw .missingProperty(
                instruction: instructionIndex,
                script: resolved.script.name,
                property: propertyName
            )
        }
        try pushFrame(
            setter,
            instanceHandle: instance.handle,
            arguments: [value],
            completion: .discard
        )
        return .next
    }

    private func setAutomatic(
        _ resolved: PapyrusResolvedProperty, of instance: PapyrusInstance, to value: PapyrusValue
    ) throws(PapyrusFault) {
        let propertyName = resolved.property.name
        guard let variableName = resolved.property.automaticVariableName else {
            throw .invalidOperand(
                instruction: instructionIndex,
                detail: "automatic property \(propertyName) has no backing variable"
            )
        }
        let converted = try stored(
            value, as: PapyrusType(name: resolved.property.typeName), in: variableName
        )
        guard
            instance.setValue(
                converted,
                named: variableName,
                declaredBy: resolved.script.name
            )
        else {
            throw .invalidOperand(
                instruction: instructionIndex,
                detail: "automatic property \(propertyName) backing variable is missing"
            )
        }
    }

    /// A form with several scripts maps to one instance. A member used through a typed
    /// variable belongs to the script of that type, so it goes to that sibling.
    func declaredReceiver(
        _ handle: PapyrusObjectHandle,
        operand: PexValue,
        frame: PapyrusFrame
    ) -> PapyrusObjectHandle {
        guard case let .object(typeName) = declaredType(of: operand, frame: frame) else {
            return handle
        }
        // A stopped quest's handle has no instance until first use, which attaches its
        // scripts as the game keeps them, so a method called on it reads its variables.
        guard runtime.instance(for: handle) != nil else {
            return runtime.aliasSlotInstance?(handle, typeName)
                ?? runtime.siblingInstance?(handle, typeName) ?? handle
        }
        guard
            !runtime.resolvesObject(handle, as: typeName),
            let sibling = runtime.siblingInstance?(handle, typeName)
        else { return handle }
        return sibling
    }

    /// Nil for a property of `None`.
    private func propertyInstance(
        _ operand: PexValue,
        property: String,
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusInstance? {
        let value = try read(operand, frame: frame)
        if value == .none {
            return nil
        }
        guard case let .object(handle) = value else {
            throw .typeMismatch(
                instruction: instructionIndex,
                expected: "Object",
                actual: value.typeName
            )
        }
        if
            let instance = runtime.instance(for: declaredReceiver(
                handle,
                operand: operand,
                frame: frame
            ))
        {
            return instance
        }
        // A stopped quest's scripts attach on first use (`siblingInstance`).
        var typeName = "Object"
        if case let .object(declared) = declaredType(of: operand, frame: frame) {
            typeName = declared
        }
        guard
            let sibling = runtime.siblingInstance?(handle, typeName),
            let instance = runtime.instance(for: sibling)
        else {
            throw .missingProperty(
                instruction: instructionIndex, script: typeName, property: property
            )
        }
        return instance
    }

    /// A form without a script instance, such as a cart or a global, still has the
    /// properties of its declared type. `Motion_Keyframed` is a getter of `ObjectReference`
    /// that returns 4; `GlobalVariable.Value` has a getter and a setter. Nil `setting` reads.
    private func instancelessAccess(
        _ name: String,
        receiver operand: PexValue,
        access: (setting: PapyrusValue?, destination: PexValue),
        frame: PapyrusFrame
    ) throws(PapyrusFault) -> PapyrusFlow? {
        let (value, destination) = access
        guard
            case let .object(handle) = try read(operand, frame: frame),
            runtime.instance(for: handle) == nil,
            case let .object(typeName) = declaredType(of: operand, frame: frame),
            runtime.siblingInstance?(handle, typeName) == nil
        else { return nil }
        for owner in try runtime.indexChain(from: typeName) {
            guard
                let property = owner.script.properties
                    .first(where: { PapyrusRuntime.matches($0.name, name) })
            else { continue }
            let handler = owner.handler(ofProperty: property.name, writing: value != nil)
            guard let handler, !property.flags.contains(.automatic) else { return nil }
            try pushFrame(
                PapyrusResolvedFunction(owner: owner, compiled: handler),
                instanceHandle: handle,
                arguments: value.map { [$0] } ?? [],
                completion: value == nil ? .assign(destination) : .discard
            )
            return .next
        }
        return nil
    }

    private func propertyName(_ operand: PexValue) throws(PapyrusFault) -> String {
        guard let name = operand.stringValue else {
            throw .invalidOperand(
                instruction: instructionIndex,
                detail: "property name is not a string-table value"
            )
        }
        return name
    }
}
