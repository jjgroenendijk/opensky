// What a sub-graph reads from its actor: the placement and the cast strength before each
// step, three variables once, at the attach, and a worn tail's two speeds at each step. See
// docs/skyrim/animation/effect-graphs.md.

import OpenSkyBehavior
import OpenSkyWorldInterface

extension EffectGraphCoordinator {
    func prepare(_ entry: Running, world: any EffectGraphWorld) {
        switch entry.attachment.anchor {
        case let .point(position):
            entry.instance.physics
                .characterContext = BehaviorCharacterContext(worldPosition: position)
        case let .actor(actor):
            guard let character = world.character(of: actor) else { return }
            entry.actorRig = character.rig
            entry.instance.characterContext = character.context
            entry.instance.setVariable(
                .real(character.castStrength), named: SubGraphNames.castStrength
            )
            if !entry.hasAttachValues {
                entry.hasAttachValues = true
                Self.setAttachValues(
                    hand: entry.attachment.hand, actor: character.variables,
                    into: entry.instance
                )
            }
            if case .armorAddon = entry.attachment.id, entry.controlsBaseSkeleton {
                Self.copy(SubGraphNames.tailSpeeds, from: character.variables, into: entry.instance)
            }
            if case .weapon = entry.attachment.id {
                Self.copy(
                    [SubGraphNames.weaponSpeed], from: character.variables, into: entry.instance
                )
            }
        }
    }

    static func copy(
        _ names: [String], from actor: BehaviorVariableStore?, into graph: BehaviorGraphInstance
    ) {
        for name in names {
            if let value = actor?.value(of: name) {
                graph.setVariable(value, named: name)
            }
        }
    }

    /// The values the game sets on a sub-graph once, at the attach. A value the sub-graph
    /// writes later stays in the sub-graph.
    static func setAttachValues(
        hand: SubGraphHand?, actor: BehaviorVariableStore?, into graph: BehaviorGraphInstance
    ) {
        graph.setVariable(.bool(hand == .right), named: SubGraphNames.rightHand)
        graph.setVariable(.bool(hand == .left), named: SubGraphNames.leftHand)
        let handType = hand == .left ? SubGraphNames.actorLeftHandType
            : SubGraphNames.actorRightHandType
        if hand != nil, let value = actor?.value(of: handType) {
            graph.setVariable(value, named: SubGraphNames.handType)
        }
    }
}

/// The variables a sub-graph gets at the attach, and its live cast-strength channel.
nonisolated enum SubGraphNames {
    static let rightHand = "bRightHand"
    static let leftHand = "bLeftHand"
    static let handType = "iHandType"
    static let castStrength = "fCastStrength"
    static let actorRightHandType = "iRightHandType"
    static let actorLeftHandType = "iLeftHandType"
    static let weaponSpeed = "weaponSpeedMult"
    static let tailSpeeds = ["SpeedSampled", "HorseSpeedSampled"]
}
