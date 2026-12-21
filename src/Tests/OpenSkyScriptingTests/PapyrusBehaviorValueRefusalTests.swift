// The behaviour values, such as Aggression, have named levels: scripts may set one of
// them and nothing else. Error strings are the game's.

@testable import OpenSkyScripting
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusBehaviorValueRefusalTests {
    private static func call(_ name: String) -> PapyrusNativeCall {
        PapyrusNativeCall(
            kind: .method, scriptName: "Actor", functionName: "SetActorValue", receiver: nil,
            arguments: [.string(name)]
        )
    }

    @Test func aBehaviorValueCannotBeForcedOrRestored() {
        let call = Self.call("Aggression")
        #expect(PapyrusNativeFunctions.ActorNatives.behaviorValueRefusal(call, index: 0)
            == .failed(.invalidArguments(
                function: "Actor.SetActorValue",
                detail: "Actor value \"Aggression\" cannot be modified in scripts."
            )))
        #expect(PapyrusNativeFunctions.ActorNatives.behaviorValueRefusal(call, index: 24) == nil)
    }

    @Test func aSetTakesOnlyOneOfTheLevels() {
        let call = Self.call("Aggression")
        let refusal = { (value: Float) in
            PapyrusNativeFunctions.ActorNatives.behaviorLevelRefusal(call, index: 0, value: value)
        }
        #expect(refusal(0) == nil)
        #expect(refusal(3) == nil)
        for value: Float in [4, -1, 1.5] {
            #expect(refusal(value) == .failed(.invalidArguments(
                function: "Actor.SetActorValue",
                detail: "\(value) is an illegal value for \"Aggression\""
            )))
        }
        #expect(PapyrusNativeFunctions.ActorNatives
            .behaviorLevelRefusal(call, index: 24, value: 500) == nil)
    }
}
