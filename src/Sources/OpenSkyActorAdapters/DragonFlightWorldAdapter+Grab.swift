// What a dragon's grab reads and does: the target's place, the clips, and the kill
// (docs/skyrim/world/dragon-grab.md).

import Foundation
public import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension DragonFlightWorldAdapter: DragonGrabWorld {
    private static let attackAction = "ActionRightPowerAttack"

    public func grabTarget(_ target: ReferenceKey) -> DragonGrabTarget? {
        guard
            let state = game.scripts.bridge?.referenceState(for: target),
            state.enableState.isEnabled
        else { return nil }
        let actor = game.actorWorld.combatActor(key: target)
        let feet = actor?.feet ?? state.transform.position
        return DragonGrabTarget(
            feet: feet, aim: grabBodies.aimPoint(of: target) ?? feet,
            isDown: actor?.isDead == true || grabBodies.game.ragdoll.isDownedEssential(target)
        )
    }

    public func grabClips(for actor: ReferenceKey, target: ReferenceKey) -> DragonGrabClips? {
        let setup = FlightSetup(owner: self)
        let clips = game.idleWorld.idles.sequenceClips(
            Self.attackAction, for: actor, target: target, variables: setup.variables(of: actor)
        )
        return DragonGrabClips(clips.map {
            DragonSequenceClip(
                clip: setup.clip($0.event, travel: $0.travel, of: actor), idle: $0.idle
            )
        })
    }

    public func flightIdlePasses(
        _ idle: ResolvedFormID, for actor: ReferenceKey, target: ReferenceKey
    ) -> Bool {
        game.idleWorld.idles.idlePasses(idle, for: actor, target: target)
    }

    public func grabClipIsTweening(_ actor: ReferenceKey) -> Bool {
        game.actorGraphs.variable(named: DragonFlightGraphNames.isTweening, on: actor)?
            .boolValue == true
    }

    public func seizeGrabTarget(_ target: ReferenceKey, by actor: ReferenceKey) {
        guard let bridge = game.scripts.bridge else { return }
        bridge.updateScriptedState(of: target) {
            $0.setFlag(ScriptedStateName.deferredKill, nil)
        }
        bridge.killActor(target, killer: actor, manner: .straightToRagdoll)
    }

    public func carryGrabTarget(_ target: ReferenceKey, by actor: ReferenceKey, node: String) {
        grabBodies.carry(target, by: actor, node: node)
    }

    public func releaseGrabTarget(_ target: ReferenceKey, by actor: ReferenceKey, node: String) {
        grabBodies.release(target, by: actor, node: node)
    }
}
