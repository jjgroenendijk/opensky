// The idle selector, clip cache, and report book-keeping of `IdleCoordinator`.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRuntimeState
import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import simd

extension IdleCoordinator.Playing {
    /// A held idle sends its clip's annotations again on every loop.
    mutating func repeatLoops(until now: Float) {
        let duration = clip.animation.duration
        while let loopStart = loopEnd, loopStart <= now, duration > 0 {
            events += IdleCore.markEvents(
                marks, clipDuration: duration, seconds: duration
            ).map { IdleAnimationEvent(time: loopStart + $0.time, name: $0.name) }
            loopEnd = loopStart + duration
        }
    }
}

extension IdleCoordinator.Playing {
    /// A bone of the clip at `now`, in the actor's root frame.
    func boneMatrix(named bone: String, at now: Float) -> float4x4? {
        guard
            now < end,
            let pose = clip.worldPose(at: max(0, now - start)),
            let index = pose.bones.index(of: bone),
            pose.matrices.indices.contains(index)
        else { return nil }
        return pose.matrices[index]
    }

    func bone(named bone: String, at now: Float) -> SIMD3<Float>? {
        boneMatrix(named: bone, at: now).map { matrix in
            SIMD3(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z)
        }
    }

    /// Where the bone faces: the bind pose faces +Y, so this is +Y turned as the clip
    /// turns the bone away from its bind pose.
    func boneForward(named bone: String, at now: Float) -> SIMD3<Float>? {
        guard
            let posed = boneMatrix(named: bone, at: now),
            let index = clip.boneIndex.index(of: bone)
        else { return nil }
        let bind = clip.bindWorldMatrices
        guard bind.indices.contains(index) else { return nil }
        let turn = posed * bind[index].inverse
        let forward = turn * SIMD4<Float>(0, 1, 0, 0)
        return SIMD3(forward.x, forward.y, forward.z)
    }
}

/// The condition checks the idle selector runs.
enum IdleConditionChecks {
    /// The name of the first function whose condition fails, or nil when all pass.
    static func firstFailingFunction(
        in conditions: [Condition], context: ConditionContext
    ) -> String? {
        var evaluator = ConditionEvaluator(context: context)
        return evaluator.firstFailure(in: conditions).map(evaluator.functionName(of:))
    }

    /// One attack and whether it kills, for `ShouldAttackKill`.
    static func attack(
        attacker: ReferenceKey, target: ReferenceKey, kills: Bool
    ) -> AttackKillResolution {
        AttackKillResolution(attacks: [
            AttackKillResolution.Attack(attacker: attacker, target: target, kills: kills)
        ])
    }
}

extension IdleCoordinator {
    func conditionContext(for actor: ReferenceKey) -> ConditionContext {
        ClipConditions(host: self).conditionContext(for: actor)
    }

    /// Within one `advance`, actors share the world's context until a state write.
    func worldConditionContext() -> ConditionContext {
        guard let world else { return ConditionContext() }
        guard isAdvancing else { return world.idleConditionContext() }
        let sequence = world.idleStateSequence
        if let passContext, passContext.sequence == sequence {
            return passContext.context
        }
        let context = world.idleConditionContext()
        passContext = (sequence, context)
        return context
    }

    /// `target` replaces the furniture as the conditions' Target, such as a dragon's perch.
    /// `adjust` adds what only the caller knows, such as whether its attack kills.
    func selector(
        for actor: ReferenceKey,
        target: ReferenceKey? = nil,
        adjust: ((inout ConditionContext) -> Void)? = nil
    ) -> IdleSelector {
        Selection.selector(self, for: actor, target: target, adjust: adjust)
    }

    /// The project folder of the actor's graph, read from its skeleton path:
    /// `meshes\actors\character\` for a human.
    func graphProject(of actor: ReferenceKey) -> String? {
        let skeleton = actorPlayback(actor)?.clip.skeletonMeshPath
            ?? (actor == .player ? Self.playerSkeletonPath : nil)
        return skeleton.flatMap(IdleCore.graphProject(skeletonMeshPath:))
    }

    /// Drops what the ending idle showed without a graph. A finite clip retires on its own; a held
    /// one is stopped. An idle that ends by itself keeps its clip set.
    func endIdle(of actor: ReferenceKey, byItself: Bool = false) {
        positions[actor] = nil
        guard let playing = sessions[actor]?.playing else { return }
        defer {
            if !byItself {
                world?.idleStopped(on: actor, isInstant: !playing.end.isFinite)
            }
        }
        if !playing.end.isFinite, playing.throughGraph {
            _ = world?.raiseIdleEvent(Self.defaultStateEvent, state: nil, on: actor)
        } else if !playing.end.isFinite {
            actorPlayback(actor)?.endOverride()
        }
        endObjects(of: actor)
    }

    /// The end of a part of a package stops the idle, so the clips of one that ended by itself
    /// before go too.
    func letEndedClipsGo(actors: [ReferenceKey: IdleActorPresence]) {
        let procedures = actors.compactMapValues(\.procedure)
        for actor in lastProcedures.keys.sorted() where actors[actor] != nil {
            if procedures[actor] != lastProcedures[actor], sessions[actor]?.playing == nil {
                world?.idleStopped(on: actor, isInstant: false)
            }
        }
        lastProcedures = procedures
    }

    /// A bone of the clip `actor` plays now, in the actor's root frame. The player's
    /// seat idle places its eye this way.
    public func idleBone(of actor: ReferenceKey, named bone: String) -> SIMD3<Float>? {
        guard let now = world?.idleAnimationTime else { return nil }
        return sessions[actor]?.playing?.bone(named: bone, at: now)
    }

    /// Where the bone faces in the actor's root frame: the bind pose faces +Y, so this
    /// is +Y turned as the clip turns the bone away from its bind pose.
    public func idleBoneForward(of actor: ReferenceKey, named bone: String) -> SIMD3<Float>? {
        guard let now = world?.idleAnimationTime else { return nil }
        return sessions[actor]?.playing?.boneForward(named: bone, at: now)
    }

    /// The start of the idle `actor` plays now, so a caller acts once per idle.
    public func idleStart(of actor: ReferenceKey) -> Float? {
        sessions[actor]?.playing?.start
    }

    func failed(_ actor: ReferenceKey, source: String, _ reason: String) -> IdleReport {
        record(IdleReport(
            actor: actor, source: source, trace: [], chosen: nil, plan: nil, seconds: 0,
            failure: reason
        ))
    }

    func record(_ report: IdleReport) -> IdleReport {
        reports[report.actor] = report
        if report.failure == nil, let chosen = report.chosen {
            idleStarted(chosen)
        }
        return report
    }
}

extension IdleCoordinator {
    /// Builds the condition context of an idle.
    struct ClipConditions {
        let host: IdleCoordinator

        func conditionContext(for actor: ReferenceKey) -> ConditionContext {
            var context = host.worldConditionContext()
            context.subject = actor
            context.furniture = host.furnitureResolution
            // A furniture idle tests the furniture as its Target, such as its keywords.
            context.target = host.furnitureUses[actor]?.furniture
            return context
        }
    }
}
