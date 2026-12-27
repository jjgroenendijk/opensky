// A `BGSGamebryoSequenceGenerator` names the NIF sequence its graph's own mesh plays,
// such as `mCharge` on a hand effect.

import Foundation
import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import Testing

struct BehaviorGamebryoSequenceTests {
    @Test func aReachedSequenceGeneratorIsRecordedForItsStep() {
        var table = BehaviorObjectTable()
        let root = table.add(
            BGSGamebryoSequenceGenerator(
                node: BehaviorFixture.nodeHeader("mChargeSequence"),
                sequence: "mCharge", blendModeFunction: 0, percent: 1, unresolved: []
            ),
            at: 0x100
        )
        let graph = BehaviorFixture.instance(root: root, table: table)
        #expect(graph.gamebryoSequences.isEmpty)
        graph.update(deltaTime: 1 / 30)
        #expect(graph.gamebryoSequences == ["mCharge"])
        graph.deactivate()
        #expect(graph.gamebryoSequences.isEmpty)
    }

    /// The flame of a held spell: the long sequence has the percent and the short one the rest,
    /// both bound to the flame's length.
    @Test(arguments: [(Float(0.25), Float(0.25)), (2, 1)])
    func aBoundPercentWeighsTheSequence(length: Float, weight: Float) {
        for (mode, expected) in [(0, 1), (1, weight), (2, 1 - weight)] {
            var table = BehaviorObjectTable()
            let bindings = table.add(
                BehaviorFixture.bindingSet([BehaviorBindingSpec("fPercent", 0)]), at: 0x50
            )
            let root = table.add(
                BGSGamebryoSequenceGenerator(
                    node: BehaviorFixture.nodeHeader("spray", bindingSet: bindings),
                    sequence: "mSprayLong", blendModeFunction: mode, percent: 0, unresolved: []
                ),
                at: 0x100
            )
            let graph = BehaviorFixture.instance(
                root: root, table: table,
                data: BehaviorFixture.graphData(variables: [
                    BehaviorVariableSpec("fFlameProjectileLength", .real, length)
                ])
            )
            graph.update(deltaTime: 0.1)
            #expect(graph.playedSequences.map(\.weight) == [expected])
        }
    }

    /// The Helgen tower wall: a clip and a mesh sequence, each at weight 1. The sequence sets
    /// no bone, so the clip moves its bones the whole way.
    @Test func aSequenceTakesNoShareOfABlend() {
        var table = BehaviorObjectTable()
        let clip = table.add(
            BehaviorFixture.clipGenerator("open", animationName: "right"), at: 0x100
        )
        let sequence = Self.sequence(in: &table, at: 0x110)
        for children in [[clip, sequence], [sequence, clip]] {
            let weighted = children.enumerated().map { index, child in
                table.add(
                    BehaviorFixture.blenderChild(generator: child, weight: 1),
                    at: 0x200 + index * 0x10 + (children[0] == clip ? 0 : 0x40)
                )
            }
            let root = table.add(
                BehaviorFixture.blender("Blend00", children: weighted),
                at: children[0] == clip ? 0x300 : 0x310
            )
            let graph = BehaviorFixture.instance(
                root: root, table: table,
                clips: BehaviorFixture.staticClipPair(left: 0, right: 10)
            )
            #expect(abs(graph.update(deltaTime: 0.1).bones[1].translation.x - 10) < 1e-4)
            #expect(graph.gamebryoSequences == ["playanim02"])
        }
    }

    /// Nothing sets the bone, so it rests.
    @Test func aBoneNobodySetsTakesTheReferencePose() {
        var table = BehaviorObjectTable()
        let root = Self.sequence(in: &table, at: 0x100)
        let graph = BehaviorFixture.instance(root: root, table: table)
        #expect(graph.update(deltaTime: 0.1).bones == BehaviorFixture.skeleton().referencePose)
    }

    private static func sequence(
        in table: inout BehaviorObjectTable, at offset: Int
    ) -> HKXPointerTarget {
        table.add(
            BGSGamebryoSequenceGenerator(
                node: BehaviorFixture.nodeHeader("sequence"),
                sequence: "playanim02", blendModeFunction: 0, percent: 1, unresolved: []
            ),
            at: offset
        )
    }
}
