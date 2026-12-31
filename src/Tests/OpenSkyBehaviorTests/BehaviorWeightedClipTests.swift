// The clips an event blends, weighted the way a flying dragon's path builder weighs them.
// One machine enters a cyclic parametric blender of two clips, at 0 and 0.5, whose blend
// parameter is bound to `TweenEntryDirection` (docs/skyrim/world/dragon-landing.md#approach-clips).

import Foundation
@testable import OpenSkyBehavior
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsTesting
import Testing

struct BehaviorWeightedClipTests {
    private static let behaviorGraph = 0x000
    private static let graphData = 0x0A0
    private static let stringData = 0x120
    private static let eventNamePointers = 0x160
    private static let variableNamePointers = 0x168
    private static let eventName = 0x170
    private static let variableName = 0x180
    private static let machine = 0x1C0
    private static let statePointers = 0x270
    private static let state = 0x280
    private static let blender = 0x300
    private static let childPointers = 0x3A0
    private static let children = [0x3C0, 0x410]
    private static let clips = [0x480, 0x5A0]
    private static let transitions = 0x6C0
    private static let transitionElements = 0x6E0
    private static let bindingSet = 0x740
    private static let bindingElements = 0x780
    private static let memberPath = 0x7C0
    private static let clipNames = [0x7E0, 0x800]
    private static let animationNames = [0x7F0, 0x810]
    private static let direction = "TweenEntryDirection"

    private static func graph(mirrored: Int = 1) throws -> HKXObjectGraph {
        var fixture = HKBNodeFixture(payloadSize: 0x840)
        fixture.addObject("hkbBehaviorGraph", at: behaviorGraph)
        fixture.addObject("hkbBehaviorGraphData", at: graphData)
        fixture.addObject("hkbBehaviorGraphStringData", at: stringData)
        fixture.addObject("hkbStateMachine", at: machine)
        fixture.addObject("hkbStateMachineStateInfo", at: state)
        fixture.addObject("hkbBlenderGenerator", at: blender)
        for (child, clip) in zip(children, clips) {
            fixture.addObject("hkbBlenderGeneratorChild", at: child)
            fixture.addObject("hkbClipGenerator", at: clip)
        }
        fixture.addObject("hkbStateMachineTransitionInfoArray", at: transitions)
        fixture.addObject("hkbVariableBindingSet", at: bindingSet)

        fixture.setPointer(at: behaviorGraph + 0x80, to: machine)
        fixture.setPointer(at: behaviorGraph + 0x88, to: graphData)
        fixture.setPointer(at: graphData + 0x78, to: stringData)
        fixture.setArray(at: stringData + 0x10, count: 1, dataOffset: eventNamePointers)
        fixture.setString("Land", at: eventNamePointers, storage: eventName)
        fixture.setArray(at: stringData + 0x30, count: 1, dataOffset: variableNamePointers)
        fixture.setString(direction, at: variableNamePointers, storage: variableName)

        fixture.setInt32(0, at: machine + 0x68)
        fixture.setPointerArray(at: machine + 0x90, dataOffset: statePointers, targets: [state])
        fixture.setPointer(at: machine + 0xA0, to: transitions)
        fixture.setPointer(at: state + 0x58, to: blender)
        fixture.setInt32(0, at: state + 0x68)
        fixture.setBool(true, at: state + 0x70)
        fixture.setArray(at: transitions + 0x10, count: 1, dataOffset: transitionElements)
        fixture.setInt32(0, at: transitionElements + 0x30)
        fixture.setInt32(0, at: transitionElements + 0x34)

        writeBlender(&fixture)
        writeClip(&fixture, 0, name: "Straight", speed: 1)
        writeClip(&fixture, 1, name: "Left", speed: 2)
        fixture.setUInt8(4, at: clips[mirrored] + 0x73) // m_flags
        return try fixture.buildGraph()
    }

    private static func writeBlender(_ fixture: inout HKBNodeFixture) {
        fixture.setPointer(at: blender + 0x10, to: bindingSet)
        fixture.setFloat(0, at: blender + 0x4C)
        fixture.setFloat(0, at: blender + 0x50)
        fixture.setFloat(1, at: blender + 0x54)
        fixture.setInt16(0x30, at: blender + 0x5A)
        fixture.setPointerArray(at: blender + 0x60, dataOffset: childPointers, targets: children)
        for (index, child) in children.enumerated() {
            fixture.setPointer(at: child + 0x30, to: clips[index])
            fixture.setFloat(Float(index) * 0.5, at: child + 0x40)
            fixture.setFloat(index == 0 ? 1 : 0.5, at: child + 0x44)
        }
        fixture.setArray(at: bindingSet + 0x10, count: 1, dataOffset: bindingElements)
        fixture.setInt32(-1, at: bindingSet + 0x20)
        fixture.setString("m_blendParameter", at: bindingElements, storage: memberPath)
        fixture.setInt32(0, at: bindingElements + 0x1C)
        fixture.setUInt8(0xFF, at: bindingElements + 0x20)
    }

    private static func writeClip(
        _ fixture: inout HKBNodeFixture, _ index: Int, name: String, speed: Float
    ) {
        let base = clips[index]
        fixture.setString(name, at: base + 0x38, storage: clipNames[index])
        fixture.setString("\(name).hkx", at: base + 0x48, storage: animationNames[index])
        fixture.setFloat(speed, at: base + 0x64)
    }

    private static func clips(_ variables: [String: Float]) throws -> [BehaviorWeightedClip] {
        let graph = try Self.graph()
        let index = BehaviorEventClipIndex { $0 == "test.hkx" ? graph : nil }
        return index.weightedClips(forEvent: "Land", behaviorFile: "test.hkx", variables: variables)
    }

    @Test func theBoundVariableSharesTheBlendBetweenItsTwoChildren() throws {
        #expect(try Self.clips([Self.direction: 0.25]) == [
            BehaviorWeightedClip(
                generatorName: "Straight",
                weight: 0.5,
                playbackSpeed: 1,
                mirrored: false
            ),
            BehaviorWeightedClip(
                generatorName: "Left",
                weight: 0.25,
                playbackSpeed: 2,
                mirrored: true
            )
        ])
    }

    @Test func aParameterAtTheTopOfTheCycleCountsAsTheStart() throws {
        #expect(try Self.clips([Self.direction: 1]).map(\.generatorName) == ["Straight"])
    }

    @Test func withoutTheVariableTheBlenderKeepsItsOwnParameter() throws {
        #expect(try Self.clips([:]).map(\.weight) == [1])
    }

    /// The clip an event enters says that it plays mirrored.
    @Test(arguments: [0, 1])
    func theEnteredClipKnowsItsMirrorFlag(mirrored: Int) throws {
        let graph = try Self.graph(mirrored: mirrored)
        let index = BehaviorEventClipIndex { $0 == "test.hkx" ? graph : nil }
        let clip = try #require(index.clip(forEvent: "Land", behaviorFile: "test.hkx"))
        #expect(clip.isMirrored == ((clip.generatorName == "Left" ? 1 : 0) == mirrored))
    }

    @Test func anEventNoTransitionNamesPlaysNothing() throws {
        let graph = try Self.graph()
        let index = BehaviorEventClipIndex { $0 == "test.hkx" ? graph : nil }
        #expect(index.weightedClips(forEvent: "Fly", behaviorFile: "test.hkx", variables: [:])
            .isEmpty)
    }
}
