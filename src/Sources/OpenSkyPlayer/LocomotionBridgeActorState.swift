// The actor-state inputs of one step, written to both graphs through `write(_:to:)`, and
// the state each graph reports back.

import Foundation
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyPhysics
import OpenSkyWorldInterface

nonisolated extension LocomotionBridge {
    public var lookTargetOverride: SIMD3<Float>? {
        get { actorState.lookTargetOverride }
        set { actorState.lookTargetOverride = newValue }
    }

    func writeActorState(gait: LocomotionGait) {
        guard isPlayerGraph else { return }
        actorState.swimming = gait == .swim
        let writes = ActorStateGraphCore.writes(
            actorState,
            sprintAllowed: isSprintAllowed,
            wantsBlock: meleeIntent.block
        )
        for (name, value) in writes where name != ActorStateGraphNames.combatStance
            || declaresCombatStance
        {
            write(value, to: name)
        }
        wasCombatStance = actorState.weaponDrawn
    }

    /// Each graph reports its own tag in `iState`, which picks its speed table. A rider's graph
    /// runs the horse behaviour, so it takes the horse's values.
    func noteStateTags() {
        guard isPlayerGraph else { return }
        for instance in [graph, firstPersonGraph] {
            instance?.writeTaggedState(to: ActorStateGraphNames.state)
        }
        actorState.isDrunk = graph?.isTaggingState(ActorGraphState.npcDrunk.variableName) ?? false
        actorState.taggedPerkState = ActorGraphState.perkStates.first {
            graph?.isTaggingState($0.variableName) ?? false
        }
    }

    /// Only the horse graphs read `iCombatStance`; a character graph is not told it.
    private var declaresCombatStance: Bool {
        [graph, firstPersonGraph].contains {
            $0?.variable(named: ActorStateGraphNames.combatStance) != nil
        }
    }

    /// The value of each `iState_*` constant the graph declares. The third-person
    /// graph holds them; the first-person one stands in when it is the only one.
    var actorStateConstants: [ActorGraphState: Int32] {
        guard let source = graph ?? firstPersonGraph else { return [:] }
        var constants: [ActorGraphState: Int32] = [:]
        for state in ActorGraphState.allCases {
            if let value = source.variable(named: state.variableName) {
                constants[state] = Int32(truncatingIfNeeded: value.intValue)
            }
        }
        return constants
    }
}
