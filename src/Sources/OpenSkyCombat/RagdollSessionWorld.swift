// The world side of death and ragdoll: what `RagdollCoordinator` reads from and
// does to the running session. The app answers it; a test passes a fake.
// See docs/skyrim/physics/ragdoll.md and docs/opensky/core/coordinators.md.

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyWorldInterface
public import simd

/// One resident actor, as the death sweep and the corpse search see it.
nonisolated public struct RagdollResident: Equatable, Sendable {
    public let key: ReferenceKey
    public let position: SIMD3<Float>

    public init(key: ReferenceKey, position: SIMD3<Float>) {
        self.key = key
        self.position = position
    }
}

/// What one resident actor's animation holds right now.
nonisolated public struct RagdollActorPose: Sendable {
    public let reference: FormID
    public let cell: CellSceneLocation
    public let scale: Float
    public let actorToWorld: float4x4
    /// The skeleton `.nif` that carries the ragdoll bodies.
    public let skeletonMeshPath: String
    public let skeleton: HKASkeleton
    /// Skeleton-world matrices in bone order.
    public let animatedBoneMatrices: [float4x4]
    /// The models that hang on the skeleton's nodes.
    public let attachments: [ResolvedAttachment]

    public init(
        reference: FormID,
        cell: CellSceneLocation,
        scale: Float,
        actorToWorld: float4x4,
        skeletonMeshPath: String,
        skeleton: HKASkeleton,
        animatedBoneMatrices: [float4x4],
        attachments: [ResolvedAttachment] = []
    ) {
        self.reference = reference
        self.cell = cell
        self.scale = scale
        self.actorToWorld = actorToWorld
        self.skeletonMeshPath = skeletonMeshPath
        self.skeleton = skeleton
        self.animatedBoneMatrices = animatedBoneMatrices
        self.attachments = attachments
    }
}

nonisolated extension RagdollActorPose {
    /// The node `name` as it stands in the world.
    func struckNode(_ name: String) -> StruckNode? {
        skeleton.bones.firstIndex {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }.flatMap { index in
            animatedBoneMatrices.indices.contains(index)
                ? StruckNode(
                    name: skeleton.bones[index].name,
                    toWorld: actorToWorld * animatedBoneMatrices[index]
                ) : nil
        }
    }

    /// The weapons and the shield, each with the matrix of its node. No line tests the quiver.
    var carriedModels: [(model: ResolvedAttachment, node: float4x4)] {
        attachments.compactMap { model in
            guard
                model.isWeapon || model.isShield,
                let index = skeleton.bones.firstIndex(where: {
                    $0.name.caseInsensitiveCompare(model.bone) == .orderedSame
                }),
                animatedBoneMatrices.indices.contains(index)
            else { return nil }
            return (model, animatedBoneMatrices[index])
        }
    }
}

/// What a placed actor's record says about its death: header flag `0x200`, and the
/// `XRGD`/`XRGB` pose it lies in
/// (docs/skyrim/formats/placed-references.md#how-the-game-uses-the-reference-extras).
nonisolated public struct PlacedDeath: Equatable, Sendable {
    public let startsDead: Bool
    public let pose: RagdollStoredPose?

    public init(startsDead: Bool, pose: RagdollStoredPose?) {
        self.startsDead = startsDead
        self.pose = pose
    }
}

/// Whether a corpse's graph took the get-up of a Reanimate effect.
nonisolated public enum CorpseRiseStart: Equatable, Sendable {
    /// The graph is still loading or has not reached its ragdoll state.
    case waiting
    case playing
    /// No graph runs, or it knows no such get-up.
    case unavailable
}

/// What the `Decapitate` event does (docs/skyrim/physics/ragdoll.md#decapitation).
nonisolated public enum DecapitationCut: Equatable, Sendable {
    /// Cuts off the head at the node with this name.
    case head(node: String)
    /// Gore is off: the actor only puts on the decapitation armour.
    case armourOnly
}

/// What `RagdollCoordinator` reads from the running world.
public protocol RagdollSessionWorld: AnyObject {
    /// Resident actors in streaming order.
    var ragdollResidents: [RagdollResident] { get }
    /// Every resident cell. A ragdoll in any other cell stops simulating.
    var residentRagdollCells: Set<CellSceneLocation> { get }
    /// Ends the movement of an actor that dies. Returns the direction it moved in, or faced
    /// when it stood, as a unit vector.
    func haltDying(_ key: ReferenceKey) -> SIMD3<Float>
    /// Takes a rider that falls off its mount at once.
    func leaveMount(_ key: ReferenceKey)
    func hasZeroHealth(_ key: ReferenceKey) -> Bool
    /// Nil where the actor has no animation playback.
    func ragdollPose(of key: ReferenceKey) -> RagdollActorPose?
    /// The animated pose by bone name, which a ragdoll blends from.
    func animatedPose(of key: ReferenceKey) -> [String: float4x4]?
    /// True when the player's graph declared the name.
    func raisePlayerGraphEvent(_ name: String) -> Bool
    /// True when the NPC's graph took the event.
    func raiseActorGraphEvent(_ name: String, on key: ReferenceKey) -> Bool
    /// The event that the idle tree of `action` picks for the actor.
    func actionEvent(_ action: String, for key: ReferenceKey) -> String?
    /// Whether the NPC's graph still plays what `event` started and has a ragdoll state.
    func carriesFall(of key: ReferenceKey, after event: String) -> Bool
    /// The ragdoll modifiers the NPC's graph ran; the defaults without a graph.
    func ragdollControls(of key: ReferenceKey) -> RagdollGraphControls
    /// Puts the player's graph back in its start states, out of a death or a bleedout.
    func restartPlayerGraph()
    var ragdollStepWorld: DynamicStepWorld { get }
    /// The kill step of a death: everything that comes with `OnDying`.
    /// - Returns: how many script events were queued; 0 without a script VM.
    func beginDying(_ key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner) -> Int
    /// The dead moment: the murder report, then `OnDeath`.
    /// - Returns: how many script events were queued; 0 without a script VM.
    func finishDeath(of key: ReferenceKey, killer: ReferenceKey?) -> Int
    /// The crosshair actor, else the resident actor nearest the player.
    var selectedRagdollActor: ReferenceKey? { get }
    /// Nil without a renderer.
    var playerFeetPosition: SIMD3<Float>? { get }
    /// Points the container menu at a corpse. False when no inventory runs.
    func searchCorpse(_ key: ReferenceKey) -> Bool
    /// Plays the corpse's race loot sound: `ONAM` at the corpse, or `LNAM` at the player.
    func playLootSound(of key: ReferenceKey, closing: Bool)
    /// The plugin cell of an actor that no loaded cell holds, or nil.
    func unloadedActorHome(of key: ReferenceKey) -> CellSceneLocation?
    /// Moves the dead actor's weapon from its hand to the ground. The inventory change
    /// rebuilds the body without it.
    /// - Returns: false when no weapon dropped.
    func dropWeapon(of key: ReferenceKey) -> Bool
    /// What a decapitation does to the actor, or nil when it does nothing.
    func decapitationCut(of key: ReferenceKey) -> DecapitationCut?
    /// The blood of a cut head, on the actor's body.
    func showDecapitation(of key: ReferenceKey)
    /// Whether the scene draws the actor's cut head as a piece of its own yet.
    func drawsSeveredHead(of key: ReferenceKey) -> Bool
    /// The killer of each actor in a running paired animation, by the victim.
    var pairedKillers: [ReferenceKey: ReferenceKey] { get }
    /// Whether the actor sits or lies on furniture.
    func isOnFurniture(_ key: ReferenceKey) -> Bool
    func isParalysed(_ key: ReferenceKey) -> Bool
    /// Whether a running Grab Actor holds the actor.
    func isGrabbed(_ key: ReferenceKey) -> Bool
    /// A body a quest still needs, which the excess-dead rule keeps.
    func isCorpseKept(_ key: ReferenceKey) -> Bool
    /// Whether a script gave the dead actor an ash pile, which makes it no usable corpse.
    func hasAshPile(_ key: ReferenceKey) -> Bool
    /// Removes a body from the world for good.
    func removeCorpse(_ key: ReferenceKey)
    /// Whether zero health kills the actor now, holds the death, or starts a bleedout.
    func zeroHealthOutcome(of key: ReferenceKey, killer: ReferenceKey?) -> ZeroHealthOutcome
    /// Nil when the actor's health is unknown.
    func bleedoutHealth(of key: ReferenceKey) -> BleedoutHealth?
    /// Whether the actor is down for a limited time: it fought the player, or is hostile to
    /// the player.
    func timesBleedout(of key: ReferenceKey) -> Bool
    /// Whether the actor is not essential, not on furniture, not getting on or off a mount,
    /// and not reanimated.
    func canBleedOutPlainly(_ key: ReferenceKey) -> Bool
    /// Adds health; 0 or less changes nothing.
    func raiseHealth(by points: Float, of key: ReferenceKey)
    /// Papyrus `SetNoBleedoutRecovery(true)` keeps the actor kneeling.
    func blocksBleedoutRecovery(of key: ReferenceKey) -> Bool
    /// Refills the health of a kneeling actor for `seconds`, in which it regains `share` of
    /// its maximum before combat, perks, and its rate multiplier change that.
    func refillInBleedout(share: Float, seconds: Float, of key: ReferenceKey)
    /// The seconds the running `hkbGetUpModifier` blends over, or nil when none runs.
    func getUpDuration(of key: ReferenceKey) -> Float?
    /// Stands the corpse at `feet` and starts its reanimate clip. Asked each frame while the
    /// corpse's graph is `waiting`.
    func startCorpseRise(
        _ key: ReferenceKey, feet: SIMD3<Float>, yaw: Float?
    ) -> CorpseRiseStart
    /// Nil for an actor that does not start dead and stores no pose.
    func placedDeath(of key: ReferenceKey) -> PlacedDeath?
}

extension RagdollSessionWorld {
    public func raiseActorGraphEvent(_: String, on _: ReferenceKey) -> Bool {
        false
    }

    public func carriesFall(of _: ReferenceKey, after _: String) -> Bool {
        false
    }

    public func ragdollControls(of _: ReferenceKey) -> RagdollGraphControls {
        RagdollGraphControls()
    }

    public func unloadedActorHome(of _: ReferenceKey) -> CellSceneLocation? {
        nil
    }

    public func dropWeapon(of _: ReferenceKey) -> Bool {
        false
    }

    /// A world that cannot tell keeps every body.
    public func isCorpseKept(_: ReferenceKey) -> Bool {
        true
    }

    public func removeCorpse(_: ReferenceKey) {}

    /// A world that cannot tell lets every actor die.
    public func zeroHealthOutcome(
        of _: ReferenceKey,
        killer _: ReferenceKey?
    ) -> ZeroHealthOutcome {
        .dies
    }

    public func bleedoutHealth(of _: ReferenceKey) -> BleedoutHealth? {
        nil
    }

    public func timesBleedout(of _: ReferenceKey) -> Bool {
        false
    }

    public func canBleedOutPlainly(_: ReferenceKey) -> Bool {
        false
    }

    public func raiseHealth(by _: Float, of _: ReferenceKey) {}

    public func blocksBleedoutRecovery(of _: ReferenceKey) -> Bool {
        false
    }

    public func refillInBleedout(share _: Float, seconds _: Float, of _: ReferenceKey) {}

    public func getUpDuration(of _: ReferenceKey) -> Float? {
        nil
    }
}
