// Native registry families, fallback policy, and tally evidence.

import Foundation
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusNativeRegistryTests {
    @Test func standardInstallIsCaseInsensitiveAndEmptyIsEmpty() {
        let standard = PapyrusNativeFunctions.standardRegistry
        // Pinned so an added or lost native is a visible change.
        #expect(standard.count == 604)
        #expect(standard.contains(
            scriptName: "form", functionName: "REGISTERFORUPDATE"
        ))
        // `Alias` and `ActiveMagicEffect` declare their own timer natives.
        for script in ["alias", "ACTIVEMAGICEFFECT"] {
            #expect(standard.contains(scriptName: script, functionName: "registerforsingleupdate"))
            #expect(standard.contains(
                scriptName: script,
                functionName: "UnregisterForUpdateGameTime"
            ))
        }
        #expect(standard.contains(scriptName: "utility", functionName: "WAIT"))
        #expect(standard.contains(scriptName: "math", functionName: "sqrt"))
        #expect(standard.contains(scriptName: "objectreference", functionName: "DISABLE"))
        #expect(standard.contains(scriptName: "globalvariable", functionName: "setvalue"))
        #expect(standard.contains(scriptName: "GAME", functionName: "getplayer"))
        #expect(standard.contains(scriptName: "quest", functionName: "SETSTAGE"))
        #expect(standard.contains(scriptName: "ACTOR", functionName: "getactorvalue"))
        #expect(standard.contains(scriptName: "faction", functionName: "GETCRIMEGOLD"))
        #expect(standard.contains(scriptName: "faction", functionName: "getreaction"))
        #expect(standard.contains(scriptName: "ACTOR", functionName: "isinfaction"))
        #expect(standard.contains(scriptName: "actor", functionName: "SETRELATIONSHIPRANK"))
        #expect(standard.contains(scriptName: "Actor", functionName: "ishostiletoactor"))
        #expect(standard.contains(scriptName: "Actor", functionName: "sendtrespassalarm"))
        #expect(standard.contains(scriptName: "actor", functionName: "KILL"))
        #expect(standard.contains(scriptName: "ACTOR", functionName: "addspell"))
        #expect(standard.contains(scriptName: "spell", functionName: "CAST"))
        #expect(standard.contains(scriptName: "keyword", functionName: "SENDSTORYEVENT"))
        #expect(standard.contains(scriptName: "SCENE", functionName: "forcestart"))
        // `SetActorValue` sets the *base* value, which item 20.3 gave the
        // three primaries a store for; all three writes are registered since
        // (see PapyrusNativeActorValues.swift).
        #expect(standard.contains(scriptName: "Actor", functionName: "SetActorValue"))
        #expect(standard.contains(scriptName: "ACTOR", functionName: "modactorvalue"))
        // The two skill natives are `Game` globals acting on the player alone.
        #expect(standard.contains(scriptName: "game", functionName: "ADVANCESKILL"))
        #expect(standard.contains(scriptName: "GAME", functionName: "incrementskill"))
        #expect(standard.contains(scriptName: "actor", functionName: "ForceActorValue"))
        #expect(!PapyrusNativeRegistry.empty.contains(
            scriptName: "Utility",
            functionName: "Wait"
        ))
    }

    @Test func unimplementedNativeReturnsItsDeclaredDefaultAndIsTallied() {
        let unknown = nativeFunction(returnType: "String")
        let script = object("Unknown", functions: [("Missing", unknown)])
        let runtime = PapyrusRuntime(
            files: [PexFixture.runtimeFile(objects: [script])],
            nativeDispatch: PapyrusNativeRegistry.empty
        )

        #expect(PapyrusTestSupport.value(
            runtime.invokeStatic("Missing", on: "Unknown")
        ) == .string(""))
        #expect(runtime.tally.unimplementedNativeTotal == 1)
        #expect(runtime.tally.rankedUnimplementedNatives.first?.name == "Unknown.Missing")
        #expect(runtime.tally.rankedUnimplementedNatives.first?.count == 1)
    }

    @Test func debugAndRandomFamiliesAreDeterministic() {
        let first = PapyrusNativeRegistry(
            context: PapyrusNativeContext(seed: 42)
        )
        let second = PapyrusNativeRegistry(
            context: PapyrusNativeContext(seed: 42)
        )
        var installedFirst = first
        var installedSecond = second
        PapyrusNativeFunctions.install(into: &installedFirst)
        PapyrusNativeFunctions.install(into: &installedSecond)

        let trace = call(
            "Debug", "Trace", arguments: [.string("hello")]
        )
        #expect(installedFirst.invoke(trace) == .returned(.none))
        #expect(installedFirst.context.log.messages == ["Trace: hello"])

        let random = call(
            "Utility",
            "RandomInt",
            arguments: [.integer(-10), .integer(10)],
            returnType: .integer
        )
        #expect(installedFirst.invoke(random) == installedSecond.invoke(random))
    }

    @Test func traceStackReceivesTheCallersAndLogsAtItsSeverity() {
        final class Capture: PapyrusNativeDispatch {
            var calls: [PapyrusNativeCall] = []
            func invoke(_ call: PapyrusNativeCall) -> PapyrusNativeResult {
                calls.append(call)
                return .returned(.none)
            }
        }
        let run = PexFixture.runtimeFunction(
            returnType: "None",
            instructions: [PapyrusTestSupport.instruction(
                .callStatic, .identifier("Debug"), .identifier("TraceStack"),
                .identifier("::NoneVar"), .integer(2), .string("look"), .integer(1)
            )]
        )
        let script = PexFixture.runtimeObject(
            name: "Tracer", states: [PapyrusTestSupport.state(functions: [("Run", run)])]
        )
        let capture = Capture()
        let (runtime, handle) = PapyrusTestSupport.runtime(
            objects: [script],
            nativeDispatch: capture
        )
        _ = runtime.invoke("Run", on: handle)
        let traced = capture.calls.first
        #expect(traced?.arguments.count == 3)
        guard case let .string(stack)? = traced?.arguments[2] else {
            Issue.record("no stack")
            return
        }
        let lines = stack.split(separator: "\n")
        #expect(lines.first == "<unknown self>.Debug.TraceStack() - \"<native>\" Line ?")
        #expect(lines.last?.hasPrefix("[Tracer <>].Tracer.Run() - ") == true)

        var registry = PapyrusNativeRegistry()
        PapyrusNativeFunctions.install(into: &registry)
        if let traced {
            #expect(registry.invoke(traced) == .returned(.none))
        }
        #expect(registry.context.log.messages == [
            "warning: look\nstack:" + lines.map { "\n\t" + $0 }.joined()
        ])
    }

    @Test func invalidArgumentsReturnTheDeclaredDefaultAndReasonTally() {
        let random = PexFixture.runtimeFunction(
            returnType: "Int",
            flags: .native,
            parameters: [
                PexTypedName(name: "minimum", typeName: "Int"),
                PexTypedName(name: "maximum", typeName: "Int")
            ],
            instructions: []
        )
        let utility = object("Utility", functions: [("RandomInt", random)])
        let runtime = PapyrusRuntime(
            files: [PexFixture.runtimeFile(objects: [utility])]
        )

        #expect(PapyrusTestSupport.value(runtime.invokeStatic(
            "RandomInt",
            on: "Utility",
            arguments: [.integer(9), .integer(2)]
        )) == .integer(0))
        #expect(runtime.tally.nativeFailureTotal == 1)
        #expect(runtime.tally.rankedNativeFailures.first?.name == "Utility.RandomInt")
        #expect(runtime.tally.rankedNativeFailures.first?.count == 1)
    }

    @Test func mathAndAnimationDeviationReturnHonestValues() {
        let registry = PapyrusNativeFunctions.standardRegistry
        let sqrtCall = call(
            "Math", "Sqrt", arguments: [.float(81)], returnType: .float
        )
        #expect(registry.invoke(sqrtCall) == .returned(.float(9)))

        let animation = call(
            "ObjectReference",
            "PlayAnimationAndWait",
            arguments: [.string("Open"), .string("Opened")],
            returnType: .boolean
        )
        #expect(
            registry.invoke(animation)
                == .deviated(.boolean(true), .deferredAnimation)
        )
    }

    @Test func tallyNameTablesCapWithoutCappingTotals() {
        var limits = PapyrusLimits.standard
        limits.tallyNames = 1
        let first = object(
            "First",
            functions: [("Missing", nativeFunction(returnType: "None"))]
        )
        let second = object(
            "Second",
            functions: [("Missing", nativeFunction(returnType: "None"))]
        )
        let runtime = PapyrusRuntime(
            files: [PexFixture.runtimeFile(objects: [first, second])],
            nativeDispatch: PapyrusNativeRegistry.empty,
            limits: limits
        )
        _ = runtime.invokeStatic("Missing", on: "First")
        _ = runtime.invokeStatic("Missing", on: "Second")
        #expect(runtime.tally.unimplementedNativeTotal == 2)
        #expect(runtime.tally.rankedUnimplementedNatives.count == 1)
        #expect(runtime.tally.unnamedUnimplementedNatives == 1)
    }

    private func call(
        _ scriptName: String,
        _ functionName: String,
        arguments: [PapyrusValue],
        returnType: PapyrusType = .none
    ) -> PapyrusNativeCall {
        PapyrusNativeCall(
            kind: .staticFunction,
            scriptName: scriptName,
            functionName: functionName,
            receiver: nil,
            arguments: arguments,
            returnType: returnType
        )
    }

    private func nativeFunction(returnType: String) -> PexFunction {
        PexFixture.runtimeFunction(
            returnType: returnType,
            flags: .native,
            instructions: []
        )
    }

    private func object(
        _ name: String,
        functions: [(String, PexFunction)]
    ) -> PexObject {
        PexFixture.runtimeObject(
            name: name,
            states: [PapyrusTestSupport.state(functions: functions)]
        )
    }
}
