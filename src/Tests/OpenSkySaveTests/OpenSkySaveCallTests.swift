// PCAL chunk: round trip of every value, wake, and return kind, no chunk for no call,
// and corrupt payloads throw. See docs/opensky/formats/save-world-chunks.md.

import Foundation
import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
@testable import OpenSkyFormatsTesting
@testable import OpenSkySave
import OpenSkySaveFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

struct OpenSkySaveCallTests {
    private static let quest = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x900)
    private static let instance = PapyrusInstanceKey(
        reference: .plugin(name: "skyrim.esm", objectID: 0x14), scriptName: "waiterscript"
    )

    private func encode(_ calls: PapyrusCallSnapshot) -> Data {
        OpenSkySaveEncoder.encode(
            snapshot: .empty,
            fingerprint: OpenSkySaveFixture.fingerprint,
            metadata: OpenSkySaveFixture.metadata,
            calls: calls
        )
    }

    private func fileWithCallPayload(_ payload: Data, tag: String = "PCAL") -> Data {
        var data = encode(.empty)
        data.append(Data(tag.utf8))
        data.appendUInt32(UInt32(payload.count))
        data.append(payload)
        return data
    }

    private static func call(
        wake: PapyrusSavedWake, resume: PapyrusSavedReturn, completion: PapyrusSavedReturn
    ) -> PapyrusCallState {
        var frame = PapyrusFrameState(
            script: "waiterscript", functionOrdinal: 3, instructionCount: 9,
            instance: instance, completion: completion
        )
        frame.instructionIndex = 4
        frame.slots = [
            .none, .boolean(true), .integer(-7), .float(1.5), .string("text"),
            .instance(instance), .reference(.generated(12)), .alias(quest: quest, id: 5),
            .array(0)
        ]
        var global = PapyrusFrameState(
            script: "utilityscript", functionOrdinal: 0, instructionCount: 2,
            instance: nil, completion: .assign("result")
        )
        global.slots = [.array(0)]
        var call = PapyrusCallState(wake: wake, resume: resume, frames: [frame, global])
        call.owner = instance
        call.holdsInstance = true
        call.nativeScript = "Utility"
        call.nativeFunction = "Wait"
        call.returnType = "Bool"
        return call
    }

    /// One operand of every kind.
    private static var savedFunction: PapyrusSavedFunction {
        PapyrusSavedFunction(
            place: PexFunctionPlace(state: "Busy", name: "OnLoad", kind: .method),
            code: PexFunction(
                returnTypeName: "None", flags: [],
                parameters: [PexTypedName(name: "count", typeName: "Int")],
                localVariables: [PexTypedName(name: "::temp0", typeName: "Float")],
                instructions: [
                    PexInstruction(opcode: .assign, operands: [.identifier("a"), .string("text")]),
                    PexInstruction(opcode: .assign, operands: [.float(1.5), .integer(-3)]),
                    PexInstruction(opcode: .assign, operands: [.boolean(true), .null])
                ]
            )
        )
    }

    private static var snapshot: PapyrusCallSnapshot {
        var snapshot = PapyrusCallSnapshot()
        snapshot.arrays = [
            PapyrusSavedArray(elementType: "Int", elements: [.integer(1), .integer(2)])
        ]
        snapshot.calls = [
            call(wake: .realSeconds(2.25, answer: nil), resume: .discard, completion: .root),
            call(
                wake: .realSeconds(0, answer: .integer(4)), resume: .assign("x"),
                completion: .discard
            ),
            call(wake: .menuSeconds(1), resume: .assign(nil), completion: .assign(nil)),
            call(wake: .gameHours(0.5), resume: .root, completion: .root),
            call(
                wake: .questFragments(quest: quest, answer: .boolean(true)),
                resume: .discard, completion: .root
            ),
            call(
                wake: .questStart(quest: quest, thenFragments: true),
                resume: .discard, completion: .root
            ),
            call(wake: .lost, resume: .discard, completion: .root),
            call(wake: .storyWalk(12), resume: .assign("x"), completion: .root)
        ]
        snapshot.calls[0].fragment = PapyrusFragmentMark(ticket: 7, holdsPhase: true)
        snapshot.calls[4].awaitedTickets = 5 ..< 9
        snapshot.fragmentEvents = [PapyrusSavedFragmentEvent(
            target: instance, function: "fragment_3",
            mark: PapyrusFragmentMark(ticket: 8, holdsPhase: false)
        )]
        snapshot.questScripts = [
            PapyrusSavedQuestScript(key: instance, quest: quest),
            PapyrusSavedQuestScript(key: instance, quest: quest, aliasID: 3, isStopped: true)
        ]
        snapshot.registrations = [
            .init(target: quest, script: "waiterscript", kind: .sleep),
            .init(target: quest, script: "waiterscript", kind: .trackedStats),
            .init(target: quest, script: "waiterscript", kind: .lineOfSight(
                viewer: .player, target: .generated(3), mode: .singleLost, sees: true
            )),
            .init(target: quest, script: "waiterscript", kind: .lineOfSight(
                viewer: .player, target: quest, mode: .both, sees: nil
            )),
            .init(target: quest, script: "waiterscript", kind: .animationEvent(
                sender: .player, name: "FootLeft"
            )),
            .init(target: .player, effect: 9, script: "effectscript", kind: .timer(
                .gameTimeRepeating, interval: 2, remaining: 0.5
            ))
        ]
        snapshot.openUserLogs = ["Alpha", "beta 2"]
        snapshot.calls[0].number = 42
        snapshot.calls[0].frames[0].function = savedFunction
        snapshot.calls[1].frames[1].function = savedFunction
        snapshot.scriptTypes = [
            .init(script: "Empty", variables: []),
            .init(
                script: "WaiterScript", variables: [PexTypedName(name: "list", typeName: "Int[]")]
            )
        ]
        var ownerless = PapyrusCallState(wake: .lost, resume: .root, frames: [])
        ownerless.returnType = "None"
        snapshot.calls.append(ownerless)
        var effect = PapyrusSavedScript(
            target: .player, effect: 9, script: "effectscript",
            variables: [.init(declaringScript: "effectscript", name: "count", value: .integer(2))]
        )
        effect.activeState = "busy"
        snapshot.scripts = [
            PapyrusSavedScript(
                target: quest, script: "waiterscript",
                variables: [.init(declaringScript: "waiterscript", name: "list", value: .array(0))]
            ),
            effect
        ]
        return snapshot
    }

    @Test func callsSurviveARoundTrip() throws {
        let decoded = try OpenSkySaveDecoder.decode(encode(Self.snapshot))
        #expect(decoded.calls == Self.snapshot)
    }

    @Test func brokenFunctionsThrow() {
        for (tag, payload) in [
            ("PFNC", [UInt8](repeating: 0xFF, count: 8)), ("PTYP", [1, 0, 0]),
            // One function with no names and kind 9.
            ("PFNC", [1, 0, 0, 0] + [UInt8](repeating: 0, count: 8) + [9] + [
                UInt8
            ](repeating: 0, count: 32))
        ] {
            #expect(throws: OpenSkySaveError.self) {
                try OpenSkySaveDecoder.decode(fileWithCallPayload(Data(payload), tag: tag))
            }
        }
    }

    @Test func encodingIsDeterministic() {
        #expect(encode(Self.snapshot) == encode(Self.snapshot))
    }

    @Test func noCallWritesNoChunk() throws {
        let data = encode(.empty)
        #expect(data.range(of: Data("PCAL".utf8)) == nil)
        #expect(try OpenSkySaveDecoder.decode(data).calls.isEmpty)
    }

    @Test func aBrokenRegistrationThrows() {
        // One entry: the smallest plugin key, no effect, no script name, and kind 9.
        let payload = Data([1, 0, 0, 0] + [UInt8](repeating: 0, count: 10) + [9])
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySaveDecoder.decode(fileWithCallPayload(payload, tag: "PREG"))
        }
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySaveDecoder.decode(
                fileWithCallPayload(Data([255, 0, 0, 0]), tag: "PREG")
            )
        }
    }

    @Test func scriptVariablesAloneWriteNoCallChunk() throws {
        var snapshot = PapyrusCallSnapshot()
        snapshot.scripts = Self.snapshot.scripts
        let data = encode(snapshot)
        #expect(data.range(of: Data("PCAL".utf8)) == nil)
        #expect(try OpenSkySaveDecoder.decode(data).calls == snapshot)
    }

    @Test func corruptPayloadsThrow() {
        var hugeArrayCount = Data()
        hugeArrayCount.appendUInt32(.max)
        var hugeCallCount = Data()
        hugeCallCount.appendUInt32(0)
        hugeCallCount.appendUInt32(.max)
        var unknownValueTag = Data()
        unknownValueTag.appendUInt32(1)
        unknownValueTag.append(contentsOf: [0, 0])
        unknownValueTag.appendUInt32(1)
        unknownValueTag.append(99)
        unknownValueTag.appendUInt32(0)
        for payload in [Data(), hugeArrayCount, hugeCallCount, unknownValueTag] {
            #expect(throws: OpenSkySaveError.self) {
                try OpenSkySaveDecoder.decode(fileWithCallPayload(payload))
            }
        }
    }

    @Test(arguments: ["PFRG", "PQSC"])
    func aTruncatedQuestChunkThrowsAtEveryLength(tag: String) throws {
        let whole = encode(Self.snapshot)
        let start = try #require(whole.range(of: Data(tag.utf8))).upperBound
        let size = whole[start ..< start + 4].reversed().reduce(0) { $0 << 8 | Int($1) }
        let payload = whole[(start + 4)...].prefix(size)
        for length in 0 ..< payload.count {
            #expect(throws: OpenSkySaveError.self) {
                try OpenSkySaveDecoder.decode(
                    fileWithCallPayload(Data(payload.prefix(length)), tag: tag)
                )
            }
        }
    }

    @Test func aTruncatedChunkThrowsAtEveryLength() throws {
        let whole = encode(Self.snapshot)
        let tag = try #require(whole.range(of: Data("PCAL".utf8)))
        let size = whole[tag.upperBound ..< tag.upperBound + 4].reversed()
            .reduce(0) { $0 << 8 | Int($1) }
        let payload = whole[(tag.upperBound + 4)...].prefix(size)
        for length in stride(from: 0, to: payload.count, by: 7) {
            #expect(throws: OpenSkySaveError.self) {
                try OpenSkySaveDecoder.decode(fileWithCallPayload(Data(payload.prefix(length))))
            }
        }
    }
}
