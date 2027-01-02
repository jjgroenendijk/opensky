// A fake session and a synthetic two-state graph for the sub-graph coordinator tests.

import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
@testable import OpenSkyObjectAnimation
import OpenSkyWorldInterface
import simd

@MainActor
final class FakeEffectWorld: EffectGraphWorld {
    var attached: [AttachedSubGraph] = []
    var characters: [ReferenceKey: SubGraphCharacter] = [:]
    var fired: [(String, ReferenceKey)] = []
    var bent: [ReferenceKey: [String: float4x4]] = [:]

    func attachedSubGraphs() -> [AttachedSubGraph] {
        attached
    }

    func character(of actor: ReferenceKey) -> SubGraphCharacter? {
        characters[actor]
    }

    func bendModelBones(_ bones: [String: float4x4], of actor: ReferenceKey) {
        bent[actor] = bones
    }

    func effectGraphFired(_ event: String, from actor: ReferenceKey) {
        fired.append((event, actor))
    }
}

@MainActor
enum EffectGraphFixture {
    static let caster = ReferenceKey.plugin(name: "test.esp", objectID: 0x10)
    static let other = ReferenceKey.plugin(name: "test.esp", objectID: 0x11)

    /// Two states, "Wait" and "Fire"; event 0 moves Wait to Fire.
    static func graph(
        events: [String], variables: [BehaviorVariableSpec] = []
    ) -> BehaviorGraphInstance {
        BehaviorStateMachineFixture.waitAndFire(events: events, variables: variables)
    }

    static func effect(_ id: Int, on actor: ReferenceKey) -> AttachedSubGraph {
        AttachedSubGraph(
            id: .effect(id), anchor: .actor(actor), name: "FireHand",
            modelPath: "magic\\firehand.nif"
        )
    }

    /// The coordinator holds its world weakly, so each test keeps `world` alive.
    static func running(
        _ entries: [(AttachedSubGraph, BehaviorGraphInstance)],
        world: FakeEffectWorld = FakeEffectWorld()
    ) -> (EffectGraphCoordinator, FakeEffectWorld) {
        world.attached = entries.map(\.0)
        let effects = EffectGraphCoordinator(world: world, files: { nil })
        for (attachment, instance) in entries {
            effects.start(attachment, project: "meshes\\magic\\fire.hkx", instance: instance)
        }
        effects.tick(deltaTime: 0.1)
        return (effects, world)
    }
}
