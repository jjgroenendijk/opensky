// A cut head: the `Decapitate` animation event cuts it, and it flies along the neck and the
// killer's weapon (docs/opensky/physics/ragdoll.md#decapitation).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
import OpenSkyWorldState
import simd

/// Where a killer's weapon was in the last two frames, in world space.
nonisolated struct WeaponTrack: Equatable, Sendable {
    var previous: SIMD3<Float>?
    var latest: SIMD3<Float>

    var motion: SIMD3<Float> {
        previous.map { latest - $0 } ?? .zero
    }
}

nonisolated enum DecapitationLaunch {
    /// The way a cut head leaves: from its parent node to the head, plus the way the weapon
    /// moves, each with the same weight. Nil when neither has a direction.
    static func direction(neck: SIMD3<Float>, weapon: SIMD3<Float>) -> SIMD3<Float>? {
        unit(unit(neck) + unit(weapon)).nonZero
    }

    private static func unit(_ vector: SIMD3<Float>) -> SIMD3<Float> {
        simd_length_squared(vector) > 1e-8 ? simd_normalize(vector) : .zero
    }
}

nonisolated extension SIMD3<Float> {
    fileprivate var nonZero: Self? {
        self == .zero ? nil : self
    }
}

extension RagdollCoordinator {
    /// The weapon's node on an actor skeleton.
    static let weaponBone = "Weapon"

    /// Cuts off a dead `key`'s head, for a debug command. The node is kept with the death,
    /// so the body stays headless after a save.
    /// - Returns: false for a living actor, one already cut, or one with no head part.
    @discardableResult
    public func dismember(_ key: ReferenceKey) -> Bool {
        guard store.component(ActorDeathState.self, for: key)?.isDead == true else {
            return false
        }
        return decapitate(key)
    }

    /// The `Decapitate` animation event: cuts the head and does not kill, so an actor
    /// at the block loses its head before its clip kills it
    /// (docs/skyrim/animation/idle-runtime.md). With gore off the head stays on.
    /// - Returns: false for an actor already decapitated, or one with no head part.
    @discardableResult
    public func decapitate(_ key: ReferenceKey) -> Bool {
        let state = store.component(ActorDeathState.self, for: key)
            ?? ActorDeathState(isDead: false)
        guard
            !state.isDecapitated,
            let cut = world.decapitationCut(of: key),
            let pose = world.ragdollPose(of: key)
        else { return false }
        switch cut {
        case .armourOnly:
            var dressed = state
            dressed.wearsDecapitationArmour = true
            store.set(dressed, for: key, in: pose.cell)
        case let .head(node):
            cutHead(of: key, at: node, pose: pose, state: state)
        }
        return true
    }

    private func cutHead(
        of key: ReferenceKey, at node: String, pose: RagdollActorPose, state: ActorDeathState
    ) {
        let drawn = RagdollDeathEffects(owner: self).drawnPose(of: key, pose: pose)
        // Read before the cut is stored, because that write rebuilds the body.
        let launch = world.isOnFurniture(key) ? nil : DecapitationLaunch.direction(
            neck: Self.neckDirection(of: node, drawn: drawn, pose: pose),
            weapon: killer(of: key).flatMap { weaponTracks[$0]?.motion } ?? .zero
        )
        var cut = state
        cut.severedNode = node
        store.set(cut, for: key, in: pose.cell)
        world.showDecapitation(of: key)
        severedHeads[key] = SeveredHead(
            key: key, cell: pose.cell, node: node, pose: drawn,
            actorToWorld: pose.actorToWorld, launch: launch
        )
        deathEffects.dismemberments += 1
    }

    /// Follows the weapon of every actor that may cut a head: each killer in a paired
    /// animation, and each attacker of a recent hit.
    func trackWeapons() {
        let deaths = RagdollDeathEffects(owner: self)
        let killers = Set(world.pairedKillers.values)
            .union(recentHits.keys.compactMap { deaths.recentHit(on: $0)?.attacker })
        weaponTracks = weaponTracks.filter { killers.contains($0.key) }
        for killer in killers {
            guard
                let weapon = world.animatedPose(of: killer)?[Self.weaponBone],
                let pose = world.ragdollPose(of: killer)
            else {
                weaponTracks[killer] = nil
                continue
            }
            let point = pose.actorToWorld * weapon.columns.3
            weaponTracks[killer] = WeaponTrack(
                previous: weaponTracks[killer]?.latest, latest: SIMD3(point.x, point.y, point.z)
            )
        }
    }

    private func killer(of key: ReferenceKey) -> ReferenceKey? {
        world.pairedKillers[key] ?? lastHit(on: key)?.attacker
    }

    /// From the parent of `node` to `node` as the body is drawn, in world space. Zero when
    /// the skeleton has no such parent.
    private static func neckDirection(
        of node: String, drawn: [String: float4x4], pose: RagdollActorPose
    ) -> SIMD3<Float> {
        let bones = pose.skeleton.bones
        guard
            let index = bones.firstIndex(where: { $0.name == node }),
            pose.skeleton.parentIndices.indices.contains(index)
        else { return .zero }
        let parent = Int(pose.skeleton.parentIndices[index])
        guard
            bones.indices.contains(parent),
            let head = drawn[node], let neck = drawn[bones[parent].name]
        else { return .zero }
        let along = pose.actorToWorld * (head.columns.3 - neck.columns.3)
        return SIMD3(along.x, along.y, along.z)
    }
}
