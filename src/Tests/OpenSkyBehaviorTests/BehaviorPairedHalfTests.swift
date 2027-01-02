// Which half of a pair a graph would start on an event, asked before the event is sent
// (docs/skyrim/animation/paired-animations.md#the-test-for-room).

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorPairedHalfTests {
    /// The `2_` half starts 121 units in front of the shared origin.
    private struct KillClip: BehaviorClip {
        let duration: Float = 1
        let trackNames: [String?] = ["2_", "NPC"]

        func samples(at _: Float) -> [HKABoneTransformSample] {
            [SIMD3<Float>(0, 121, 0), .zero].enumerated().map {
                HKABoneTransformSample(boneIndex: $0, pose: HKABonePose(
                    translation: $1, rotation: BehaviorPoseMath.identityRotation, scale: .one
                ))
            }
        }
    }

    private static var clips: BehaviorClipTable {
        BehaviorClipTable(byName: ["kill": KillClip()])
    }

    private static let global = BehaviorTransitionFlag.globalWildcard
        | BehaviorTransitionFlag.localWildcard | BehaviorTransitionFlag.disableCondition

    /// `Kill` holds a machine whose start state plays nothing and whose state 1 is the half.
    private static func killFile(isWildcard: Bool) -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let clip = table.add(
            BehaviorFixture.clipGenerator("kill", animationName: "kill"), at: 0x100
        )
        let half = table.add(
            BSSynchronizedClipGenerator(
                node: BehaviorFixture.nodeHeader("sync"), clipGenerator: clip,
                syncAnimPrefix: "2_", syncClipIgnoreMarkPlacement: false, getToMarkTime: 0.3,
                markErrorThreshold: 0.1, leadCharacter: true, reorientSupportChar: true,
                applyMotionFromRoot: false, animationBindingIndex: -1, unresolved: []
            ),
            at: 0x110
        )
        let inner = ["None", "Half"].enumerated().map {
            table.add(
                BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                    stateId: $0, name: $1, generator: $0 == 1 ? half : nil
                )),
                at: 0x200 + $0 * 0x10
            )
        }
        let kills = table.add(
            BehaviorStateMachineFixture.machine("kills", states: inner),
            at: 0x230
        )
        let flags = (isWildcard ? global : BehaviorTransitionFlag.disableCondition)
            | BehaviorTransitionFlag.toNestedStateIsValid
        let transitions = table.add(
            BehaviorStateMachineFixture.transitions([
                BehaviorTransitionSpec(eventId: 0, toStateId: 1, flags: flags, toNestedStateId: 1)
            ]),
            at: 0x300
        )
        let states = [
            BehaviorStateSpec(
                stateId: 0, name: "Move", transitions: isWildcard ? nil : transitions
            ),
            BehaviorStateSpec(stateId: 1, name: "Kill", generator: kills)
        ].enumerated().map {
            table.add(BehaviorStateMachineFixture.stateInfo($1), at: 0x400 + $0 * 0x10)
        }
        let root = table.add(
            BehaviorStateMachineFixture.machine(
                "root", states: states, wildcardTransitions: isWildcard ? transitions : nil
            ),
            at: 0x500
        )
        return BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(events: ["kill", "other"]),
            clips: clips
        )
    }

    private static func check(_ half: BehaviorSynchronizedMark?) throws {
        let half = try #require(half)
        #expect(half.leadsPair)
        #expect(!half.movesActor)
        #expect(half.start.translation == SIMD3(0, 121, 0))
    }

    @Test func anActiveMachinesTransitionLeadsToTheHalf() throws {
        let graph = Self.killFile(isWildcard: false)
        graph.update(deltaTime: 0.1)
        try Self.check(graph.pairedHalf(onEvent: "kill"))
        #expect(graph.pairedHalf(onEvent: "other") == nil)
        graph.update(deltaTime: 0.1)
        #expect(graph.activeStates.map(\.stateName) == ["Move"], "asking moves nothing")
    }

    /// The kill moves are global wildcards of a file that does not run yet.
    @Test func aGlobalWildcardInAnotherFileLeadsToTheHalf() throws {
        var table = BehaviorObjectTable()
        let file = table.add(
            HKBBehaviorReferenceGenerator(
                node: BehaviorFixture.nodeHeader("one"), behaviorName: "one.hkx", unresolved: []
            ),
            at: 0x100
        )
        let states = ["Walk", "Fight"].enumerated().map {
            table.add(
                BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                    stateId: $0, name: $1, generator: $0 == 1 ? file : nil
                )),
                at: 0x200 + $0 * 0x10
            )
        }
        let root = table.add(BehaviorStateMachineFixture.machine("top", states: states), at: 0x300)
        let graph = BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(events: ["kill"]),
            clips: Self.clips
        )
        graph.references = BehaviorReferenceTable(
            graphs: ["one.hkx": Self.killFile(isWildcard: true)]
        )
        graph.update(deltaTime: 0.1)
        try Self.check(graph.pairedHalf(onEvent: "kill"))
    }
}
