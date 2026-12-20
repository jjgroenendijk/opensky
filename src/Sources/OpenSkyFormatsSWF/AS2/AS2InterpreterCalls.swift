// Call and construction opcodes. All four call opcodes pop the callee, then
// the argument count, then the arguments, first argument on top.
// Spec: SWF v19 chapter 5. See docs/skyrim/formats/swf-actions.md.

import Foundation

nonisolated extension AS2Interpreter {
    func callOp(
        _ record: SWFActionRecord,
        frame: AS2Frame
    ) throws(AS2Fault) -> AS2Flow? {
        switch record.code {
        case AS2Opcode.callFunction:
            try callNamedFunction(frame, offset: record.offset)
        case AS2Opcode.callMethod:
            try callNamedMethod(frame, offset: record.offset)
        case AS2Opcode.newObject:
            try constructNamed(frame, offset: record.offset)
        case AS2Opcode.newMethod:
            try constructMethod(frame, offset: record.offset)
        case AS2Opcode.returnValue:
            .done(frame.pop())
        case AS2Opcode.defineFunction, AS2Opcode.defineFunction2:
            try defineFunction(record, frame: frame)
        default:
            nil
        }
    }

    private func callNamedFunction(_ frame: AS2Frame, offset: Int) throws(AS2Fault) -> AS2Flow {
        let name = try toString(frame.pop())
        let arguments = try popArguments(frame)
        let callee = try getVariable(name, frame: frame, offset: offset)
        guard let function = callee.functionValue else {
            runtime.noteUnanswered(name)
            try frame.push(.undefined)
            return .next
        }
        return try callPushingResult(
            function,
            AS2CallSite(thisValue: frame.thisValue, arguments: arguments, offset: offset),
            frame: frame
        )
    }

    private func callNamedMethod(_ frame: AS2Frame, offset: Int) throws(AS2Fault) -> AS2Flow {
        let nameValue = frame.pop()
        let receiver = frame.pop()
        let arguments = try popArguments(frame)
        var name = ""
        if nameValue != .undefined {
            name = try toString(nameValue)
        }
        // An empty method name calls the receiver itself, which is how
        // `super(...)` reaches the base constructor. That call's base is the
        // one the `super` binding carries; a named call's base is the prototype
        // the method was actually found on.
        var callee = receiver
        var defaultThis = AS2Value.undefined
        var base = receiver.objectValue?.superBase
        if !name.isEmpty {
            callee = try getMember(name, of: receiver, offset: offset)
            defaultThis = receiver
            base = memberHome(name, of: receiver)
        }
        let thisValue = receiver.objectValue?.superThis ?? defaultThis
        guard let function = callee.functionValue else {
            // A method on `undefined` is a miss of the receiver, which its own read
            // already counted; Flash calls nothing either.
            if receiver == .undefined || receiver == .null {
                runtime.noteUnset(name.isEmpty ? "[[call]]" : name)
            } else {
                runtime.noteUnanswered(name.isEmpty ? "[[call]]" : name)
            }
            try frame.push(.undefined)
            return .next
        }
        let site = AS2CallSite(
            thisValue: thisValue, arguments: arguments, offset: offset, base: base
        )
        return try callPushingResult(function, site, frame: frame)
    }

    private func constructNamed(_ frame: AS2Frame, offset: Int) throws(AS2Fault) -> AS2Flow {
        let name = try toString(frame.pop())
        let arguments = try popArguments(frame)
        let callee = try getVariable(name, frame: frame, offset: offset)
        guard let constructor = callee.functionValue else {
            return try missingConstructor(name, frame: frame)
        }
        return try construct(constructor, arguments: arguments, offset: offset, frame: frame)
    }

    private func constructMethod(_ frame: AS2Frame, offset: Int) throws(AS2Fault) -> AS2Flow {
        let name = try toString(frame.pop())
        let receiver = frame.pop()
        let arguments = try popArguments(frame)
        var callee = receiver
        if !name.isEmpty {
            callee = try getMember(name, of: receiver, offset: offset)
        }
        guard let constructor = callee.functionValue else {
            return try missingConstructor(name, frame: frame)
        }
        return try construct(constructor, arguments: arguments, offset: offset, frame: frame)
    }

    /// `new` on a name that is not a function: Flash pushes `undefined` and goes on.
    private func missingConstructor(_ name: String, frame: AS2Frame) throws(AS2Fault) -> AS2Flow {
        runtime.noteUnanswered(name)
        try frame.push(.undefined)
        return .next
    }

    /// `new`: a fresh object whose prototype is the constructor's `prototype`,
    /// handed to the constructor as `this`. A constructor that returns an
    /// object of its own wins, which is what the `Array` and `Object`
    /// built-ins rely on — `AS2FrameCompletion.construct` applies that rule
    /// when the constructor's frame is popped.
    func construct(
        _ constructor: AS2Object,
        arguments: [AS2Value],
        offset: Int,
        frame: AS2Frame
    ) throws(AS2Fault) -> AS2Flow {
        let prototype = constructor.lookup("prototype")?.property.value.objectValue
        let instance = AS2Object(prototype: prototype ?? runtime.objectPrototype)
        instance.define(
            .object(constructor), for: "__constructor__", flags: [.dontEnumerate, .dontDelete]
        )
        // The constructor's own `prototype` is the class it belongs to, so its
        // `super` starts from there and reaches the superclass recorded on it.
        let site = AS2CallSite(
            thisValue: .object(instance),
            arguments: arguments,
            offset: offset,
            completion: .construct(instance),
            base: prototype
        )
        let start = try startCall(constructor, site)
        switch start {
        case let .value(value):
            try frame.push(value.objectValue.map(AS2Value.object) ?? .object(instance))
            return .next
        case .pushed:
            return .called
        }
    }

    /// Pops the argument count and then the arguments. The first argument is on
    /// top of the stack, so the popped order is already the call order.
    func popArguments(_ frame: AS2Frame) throws(AS2Fault) -> [AS2Value] {
        let count = try toArgumentCount(frame.pop())
        var values: [AS2Value] = []
        values.reserveCapacity(min(count, 32))
        for _ in 0 ..< count {
            values.append(frame.pop())
        }
        return values
    }
}
