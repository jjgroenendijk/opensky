// App side of the actor sub-graphs: hands the coordinator the live effects and the worn
// armour addons, steps it in the world update, and sends a sub-graph's events on as its
// actor's.
// The rules live in `EffectGraphCoordinator` (docs/skyrim/animation/effect-graphs.md).

import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyEffects
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyMagicInterface
public import OpenSkyObjectAnimation
import OpenSkyPlayer
import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
public import simd

/// What `EffectGraphWorldAdapter` reads from the session. `GameSessionScope` conforms.
@MainActor
public protocol EffectGraphWorldHost: AnyObject, SendableMetatype {
    var actorGraphs: any ActorGraphPort { get }
    var actorWorld: any ActorWorldPort { get }
    var effects: any EffectsPort { get }
    var magic: any MagicPort { get }
    var effectGraphs: any EffectGraphPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var audioFileSystem: (any GameFileSource)? { get }
    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)?
}

public final class EffectGraphWorldAdapter {
    public let game: any EffectGraphWorldHost

    public init(game: any EffectGraphWorldHost) {
        self.game = game
    }
}

extension EffectGraphWorldAdapter: EffectGraphWorld {
    public func attachedSubGraphs() -> [AttachedSubGraph] {
        effectSubGraphs() + flameSubGraphs() + hazardSubGraphs() + armorAddonSubGraphs()
            + weaponSubGraphs()
    }

    public func character(of actor: ReferenceKey) -> SubGraphCharacter? {
        let isPlayer = actor == .player
        let graph = isPlayer
            ? game.gameSession?.locomotion.graph : game.actorGraphs.instance(of: actor)
        if let graph {
            let pose = isPlayer ? game.gameSession?.locomotion.pose : game.actorGraphs
                .pose(of: actor)
            return SubGraphCharacter(
                context: graph.characterContext, variables: graph.variables,
                rig: pose.map { SubGraphActorRig(skeleton: graph.skeleton, pose: $0) },
                castStrength: castStrength(of: actor)
            )
        }
        guard let observed = game.actorWorld.combatActor(key: actor) else { return nil }
        let context = BehaviorCharacterContext(
            worldPosition: observed.feet,
            worldRotation: ActorGraphCore.worldRotation(placementRotationZ: observed.heading)
        )
        return SubGraphCharacter(
            context: context, variables: nil, castStrength: castStrength(of: actor)
        )
    }

    private func castStrength(of actor: ReferenceKey) -> Float {
        guard let holder = game.actorWorld.actorValueHolder(for: actor) else { return 0 }
        return game.magic.archetypeActions.castStrength(on: holder)
    }

    public func bendModelBones(_ bones: [String: float4x4], of actor: ReferenceKey) {
        guard actor == .player else {
            game.actorPlayback(for: actor)?.bendModelBones(bones)
            return
        }
        game.gameSession?.playerBody?.animation.bendModelBones(bones)
        game.gameSession?.playerFirstPersonRig?.animation.bendModelBones(bones)
    }

    public func effectGraphFired(_ event: String, from actor: ReferenceKey) {
        game.gameSession?.animationEvents?.handle(event, from: actor, reachesEffectGraphs: false)
    }

    private func effectSubGraphs() -> [AttachedSubGraph] {
        game.effects.visualEffects.instances.compactMap { instance in
            guard let model = instance.spec.artModel else { return nil }
            let anchor: SubGraphAnchor = switch instance.anchor {
            case let .actor(actor), let .node(actor, _), let .weapon(actor, _): .actor(actor)
            case let .point(position), let .surface(position, _), let .facing(position, _):
                .point(position)
            }
            var hand: SubGraphHand?
            if case let .node(_, node) = instance.anchor {
                hand = SubGraphHand(magicNode: node)
            }
            return AttachedSubGraph(
                id: .effect(instance.id), anchor: anchor, name: instance.spec.name,
                modelPath: model, hand: hand
            )
        }
    }

    /// The graph of a flame model blends its sequences by the flame's length
    /// (docs/skyrim/magic/flame-spells.md#the-model).
    private func flameSubGraphs() -> [AttachedSubGraph] {
        game.effects.flames.map { flame in
            var graph = AttachedSubGraph(
                id: .effect(flame.instanceID), anchor: .point(flame.position), name: flame.model,
                modelPath: flame.model
            )
            graph.variables = ["fFlameProjectileLength": flame.lengthShare]
            return graph
        }
    }

    private func hazardSubGraphs() -> [AttachedSubGraph] {
        game.effects.hazards.compactMap { hazard in
            hazard.shown.look.model.map {
                AttachedSubGraph(
                    id: .effect(hazard.instanceID), anchor: .point(hazard.shown.position),
                    name: $0, modelPath: $0
                )
            }
        }
    }

    /// The bow or crossbow of each actor, drawn or not.
    private func weaponSubGraphs() -> [AttachedSubGraph] {
        var held: [(ReferenceKey, [ResolvedAttachment])] = game.actorWorld.combatActors()
            .compactMap { actor in
                game.actorPlayback(for: actor.key).map { (actor.key, $0.attachments) }
            }
        if let player = game.gameSession?.playerBody?.assembly.visual.attachments {
            held.append((.player, player))
        }
        return held.flatMap { actor, attachments in
            attachments.filter(\.isBow).map { bow in
                AttachedSubGraph(
                    id: .weapon(actor, model: bow.modelPath), anchor: .actor(actor),
                    name: bow.modelPath, modelPath: bow.modelPath
                )
            }
        }
    }

    private func armorAddonSubGraphs() -> [AttachedSubGraph] {
        var worn: [(ReferenceKey, [WornArmorAddon])] = game.actorWorld.combatActors()
            .compactMap { actor in
                game.actorPlayback(for: actor.key).map { (actor.key, $0.armorAddons) }
            }
        if let player = game.gameSession?.playerBody?.assembly.visual.wornArmorAddons {
            worn.append((.player, player))
        }
        return worn.flatMap { actor, addons in
            addons.map { addon in
                AttachedSubGraph(
                    id: .armorAddon(actor, armature: addon.armature.rawValue),
                    anchor: .actor(actor), name: addon.modelPath, modelPath: addon.modelPath
                )
            }
        }
    }
}
