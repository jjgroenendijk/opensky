import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
public import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AgentActorsAdapter` reads from the session.
@MainActor
public protocol AgentActorsHost: AnyObject, SendableMetatype {
    var actorGraphs: any ActorGraphPort { get }
    var actorWorld: any ActorWorldPort { get }
    var beastForms: any BeastFormWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var perks: any PerkPort { get }
    var player: any PlayerPort { get }
    var playerBeastForm: PlayerBeastForm { get }
    var ragdoll: any RagdollPort { get }
    var renderer: (any RendererPort)? { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `AgentWorldAdapter`, over its own narrow host.
struct AgentActorsAdapter {
    let hub: AgentHub
    let game: any AgentActorsHost
}

extension AgentActorsAdapter {
    func setDrunk(_ reference: String, drunk: Bool) throws(AgentFailure) -> AgentJSON {
        try DebugChanges(owner: self).setDrunk(reference, drunk: drunk)
    }

    /// `debug perk`: the grant `Actor.AddPerk` makes, which also gives the perk's abilities.
    func setPlayerPerk(_ editorID: String, owned: Bool) throws(AgentFailure) -> AgentJSON {
        try DebugChanges(owner: self).setPlayerPerk(editorID, owned: owned)
    }

    func forceBeastForm(_ name: String) throws(AgentFailure) -> AgentJSON {
        let forms: [String: PlayerBeastForm] = [
            "none": .none, "werewolf": .werewolf, "vampirelord": .vampireLord
        ]
        guard let form = forms[name] else {
            throw AgentFailure(.invalidArgument, "form must be werewolf, vampirelord, or none")
        }
        guard game.beastForms.force(form) else {
            throw AgentFailure(.notFound, "the \(name) race is not in the load order")
        }
        return ["form": .string(game.playerBeastForm.rawValue)]
    }

    func setEyes(_ reference: String, textureSet: String) throws(AgentFailure) -> AgentJSON {
        let actor = try hub.resolveReference(reference)
        guard let raw = FormID(hexText: textureSet)?.rawValue else {
            throw AgentFailure(.invalidArgument, "set must be a hex FormID")
        }
        if actor.key == .player {
            game.player.eyeTextureSet = FormID(raw)
            return ["ref": .formID(actor.formID.rawValue), "eyeTexture": eyeTexture(of: actor.key)]
        }
        guard let cell = game.streamer.cellLocation(of: actor.key) else {
            throw AgentFailure(.notFound, "\(reference) has no 3D")
        }
        game.worldState.setEyeTexture(FormID(raw), for: actor.key, in: cell)
        return ["ref": .formID(actor.formID.rawValue), "eyeTexture": eyeTexture(of: actor.key)]
    }

    func decapitate(_ reference: String) throws(AgentFailure) -> AgentJSON {
        let actor = try hub.resolveReference(reference)
        guard game.worldState.component(ActorDeathState.self, for: actor.key)?.isDead == true
        else {
            throw AgentFailure(.unsupported, "\(reference) is alive; kill it first")
        }
        guard game.ragdoll.dismember(actor.key) else {
            throw AgentFailure(.failed, "\(reference) has no head to cut, or it is cut already")
        }
        return ["ref": .formID(actor.formID.rawValue), "severed": severedState(of: actor.key)]
    }

    /// The pose the actor's record stores (`XRGD`, after `XRGB`). Null when it stores none.
    func storedPoseState(of key: ReferenceKey) -> AgentJSON {
        guard let actor = game.streamer.referenceEntry(key: key)?.placedActor else { return .null }
        let bones = actor.details.ragdollBones
        guard actor.startsDead || !bones.isEmpty else { return .null }
        return [
            "startsDead": .bool(actor.startsDead),
            "rootRotation": actor.details.ragdollBipedRotation.map { .init($0) } ?? .null,
            "bones": .array(bones.map { bone in
                [
                    "part": .number(Double(bone.boneID)),
                    "position": .init(bone.position),
                    "rotation": .init(bone.rotation)
                ]
            })
        ]
    }

    /// The cut of a decapitated actor: the node, and where its head is. Null while whole.
    func severedState(of key: ReferenceKey) -> AgentJSON {
        guard
            let node = game.worldState.component(ActorDeathState.self, for: key)?.severedNode
        else { return .null }
        let head = game.ragdoll.severedHeads[key]
        let formID = game.streamer.referenceEntry(key: key)?.formID
        let drawn = formID.flatMap { game.renderer?.scene.severedHeadPlayback(for: $0) } != nil
        return [
            "node": .string(node),
            "headPosition": head.map { .init($0.body.position) } ?? .null,
            "headResting": .bool(head?.body.isSleeping ?? false),
            "headDrawn": .bool(drawn)
        ]
    }

    /// Null for an actor without a combat style of its own.
    func combatStyle(of key: ReferenceKey) -> AgentJSON {
        guard
            let set = game.worldState.component(ReferenceCombatStyle.self, for: key),
            let id = game.scripts.bridge?.localFormID(of: set.style) else { return .null }
        return .formID(id.rawValue)
    }

    func eyeTexture(of key: ReferenceKey) -> AgentJSON {
        if key == .player {
            return game.player.eyeTextureSet.map { .formID($0.rawValue) } ?? .null
        }
        return game.worldState.component(ActorPresentationState.self, for: key)?.eyeTextureSet
            .map { .formID($0.rawValue) } ?? .null
    }

    func setRagdollLink(
        _ link: AgentRagdollLink,
        linked: Bool
    ) throws(AgentFailure) -> AgentJSON {
        try AgentRagdollLinks(hub: hub, game: game).setRagdollLink(link, linked: linked)
    }

    func physicsConstraints(of key: ReferenceKey) -> AgentJSON {
        AgentRagdollLinks(hub: hub, game: game).physicsConstraints(of: key)
    }

    /// Each ragdoll body of `key` with its bone and world position, or null with no ragdoll.
    func ragdollBodies(of key: ReferenceKey) -> AgentJSON {
        DebugChanges(owner: self).ragdollBodies(of: key)
    }
}

extension AgentActorsAdapter {
    /// The drunk, perk, and ragdoll debug commands, read and written through the hosts.
    struct DebugChanges {
        let owner: AgentActorsAdapter

        var hub: AgentHub {
            owner.hub
        }

        var game: any AgentActorsHost {
            owner.game
        }

        func setDrunk(_ reference: String, drunk: Bool) throws(AgentFailure) -> AgentJSON {
            let actor = try hub.resolveReference(reference)
            let event = drunk ? ActorGraphNames.drunkStart : ActorGraphNames.drunkStop
            let taken: Bool
            if actor.key == .player {
                guard let locomotion = game.gameSession?.locomotion else { throw hub.notReady() }
                taken = locomotion.raiseGraphEvent(named: event)
            } else {
                guard game.actorGraphs.instance(of: actor.key) != nil else {
                    throw AgentFailure(.invalidArgument, "\(reference) runs no behaviour graph")
                }
                taken = game.actorGraphs.raise(event, on: actor.key)
            }
            return [
                "ref": .formID(actor.formID.rawValue), "event": .string(event),
                "taken": .bool(taken)
            ]
        }

        func setPlayerPerk(_ editorID: String, owned: Bool) throws(AgentFailure) -> AgentJSON {
            guard
                let runtime = game.perks.runtime,
                let holder = game.actorWorld.actorValueHolder(for: .player)
            else { throw hub.notReady() }
            guard let perk = runtime.perks.perks.first(where: {
                $0.editorID?.lowercased() == editorID.lowercased()
            }) else {
                throw AgentFailure(.notFound, "no perk '\(editorID)'")
            }
            let key = ReferenceKey(resolved: perk.id)
            let changed = owned ? game.perks.add(key, to: holder) : game.perks.remove(
                key,
                from: holder
            )
            return [
                "perk": .string(perk.editorID ?? editorID), "changed": .bool(changed),
                "owned": .bool(game.perks.ownership(of: .player)?.contains(key) ?? false)
            ]
        }

        func ragdollBodies(of key: ReferenceKey) -> AgentJSON {
            guard let ragdoll = game.ragdoll.runtime?.world.instance(for: key) else { return .null }
            return .array(ragdoll.definition.bones.map { bone in
                let place = ragdoll.position(ofBone: bone.boneName)
                return [
                    "bone": .string(bone.boneName),
                    "position": place.map { AgentJSON($0) } ?? .null
                ]
            })
        }
    }
}

/// The script links and pins between ragdoll bodies, for `AgentActorsAdapter`.
struct AgentRagdollLinks {
    let hub: AgentHub
    let game: any AgentActorsHost

    /// `debug link`: what `Game.AddHavokBallAndSocketConstraint` does, through its hook.
    func setRagdollLink(
        _ link: AgentRagdollLink,
        linked: Bool
    ) throws(AgentFailure) -> AgentJSON {
        guard let hooks = game.scripts.bridge?.gameNatives else { throw hub.notReady() }
        let first = try PapyrusConstraintEnd(
            reference: hub.resolveReference(link.reference).key, node: link.node
        )
        let second = try PapyrusConstraintEnd(
            reference: hub.resolveReference(link.other).key, node: link.otherNode
        )
        guard linked else {
            let removed = hooks.removeConstraints?(first, second) ?? false
            return [
                "changed": .bool(removed),
                "constraints": physicsConstraints(of: first.reference)
            ]
        }
        let answer = Self.linkAnswer(hooks.addBallAndSocket?(first, second))
        return ["changed": answer, "constraints": physicsConstraints(of: first.reference)]
    }

    private static func linkAnswer(_ result: PapyrusNativeResult?) -> AgentJSON {
        switch result {
        case let .returned(.boolean(added)): .bool(added)
        case .suspended: .string("waiting for the model")
        default: .bool(false)
        }
    }

    /// The script links and pins that hold `key`'s bodies.
    func physicsConstraints(of key: ReferenceKey) -> AgentJSON {
        let world = game.ragdoll.runtime?.world
        let links = (world?.links ?? []).filter {
            $0.first.reference == key || $0.second.reference == key
        }.map { "\(line($0.first)) <-> \(line($0.second))" }
        let pins = ((world?.pins ?? []) + (game.streamer.dynamicBodies.pins))
            .filter { $0.end.reference == key || $0.partner.reference == key }
            .map { "\(line($0.end)) pinned to \(line($0.partner)) at \($0.point)" }
        return .array((links + pins).map(AgentJSON.string))
    }

    private func line(_ end: PhysicsLinkEnd) -> String {
        "\(end.reference) \(end.node)"
    }
}

extension AgentActorsAdapter {
    /// `state collision`: each static shape whose bounds reach within `radius` of a point,
    /// nearest first, with how far its nearest vertex or its bounds lie from the point.
    func collisionState(at point: SIMD3<Float>, radius: Float) -> AgentJSON {
        let reach = SIMD3<Float>(repeating: max(radius, 0))
        let shapes = game.streamer.collisionCandidates(
            overlapping: ModelBounds(min: point - reach, max: point + reach)
        )
        let rows = shapes.map { shape in
            (distance: Self.distance(from: point, to: shape), shape: shape)
        }.sorted { $0.distance < $1.distance }
        return [
            "position": .init(point),
            "radius": .number(Double(radius)),
            "shapes": .array(rows.map { row in
                [
                    "ref": .formID(row.shape.reference.rawValue),
                    "kind": .string(Self.kind(of: row.shape.geometry)),
                    "distance": .number(Double(row.distance)),
                    "min": .init(row.shape.bounds.min),
                    "max": .init(row.shape.bounds.max),
                    "material": row.shape.material.map { .formID($0.rawValue) } ?? .null
                ]
            }),
            "navmeshObstacles": .array(
                game.streamer.navigationObstacleCuts(near: point, radius: radius).map { cut in
                    [
                        "ref": .formID(cut.reference.rawValue),
                        "triangles": .number(Double(cut.triangles)),
                        "moving": .bool(cut.isMoving)
                    ]
                }
            )
        ]
    }

    private static func kind(of geometry: NIFCollisionGeometry) -> String {
        switch geometry {
        case .triangleSoup: "triangles"
        case .convexVertices: "convex"
        case .box: "box"
        case .sphere: "sphere"
        case .capsule: "capsule"
        }
    }

    /// To the nearest vertex of a triangle mesh, else to the shape's bounds.
    private static func distance(
        from point: SIMD3<Float>,
        to shape: StaticCollisionShape
    ) -> Float {
        if case let .triangleSoup(vertices, _) = shape.geometry, !vertices.isEmpty {
            return vertices.map { vertex in
                let world = shape.transform * SIMD4(vertex, 1)
                return simd_distance(SIMD3(world.x, world.y, world.z), point)
            }.min() ?? 0
        }
        let nearest = simd_clamp(point, shape.bounds.min, shape.bounds.max)
        return simd_distance(nearest, point)
    }
}

extension AgentActorsAdapter {
    /// At most this many awake bodies are listed, fastest first, so a reply fits one line.
    static let physicsRowLimit = 32

    /// `state physics`: how many loose bodies there are and how many are awake, the last
    /// fixed step's contacts, and each awake body with its reference, place, and speed.
    func physicsState() -> AgentJSON {
        let world = game.streamer.dynamicBodies
        let stats = world.lastStats
        let awake = world.bodies.filter { !$0.isSleeping }
            .sorted { simd_length($0.linearVelocity) > simd_length($1.linearVelocity) }
        return [
            "bodies": .number(Double(world.bodyCount)),
            "awake": .number(Double(world.activeBodyCount)),
            "sleeping": .number(Double(world.sleepingBodyCount)),
            "frozen": .bool(world.isFrozen),
            "arrival": world.arrival.map { .string($0.rawValue) } ?? .null,
            "lastStep": [
                "substeps": .number(Double(stats.substepCount)),
                "contacts": .number(Double(stats.contactCount)),
                "pairContacts": .number(Double(stats.pairContactCount))
            ],
            "awakeBodies": .array(awake.prefix(Self.physicsRowLimit).map { body in
                [
                    "ref": .formID(body.reference.rawValue),
                    "position": .init(body.position),
                    "speed": .number(Double(simd_length(body.linearVelocity)))
                ]
            })
        ]
    }
}
