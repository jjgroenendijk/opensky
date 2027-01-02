// Trap contact: each frame, the bodies of a scripted trap meet the resident
// actors, and the trap's scripts get `OnTrapHitStart`, `OnTrapHit`, and `OnTrapHitStop`.
// The contact rule lives in `TrapContactTracker`. See docs/skyrim/physics/traps.md.

import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// The trap contact pass of `ObjectAnimationWorldAdapter`.
final class ObjectTrapContactStep {
    let game: any ObjectAnimationWorldHosts
    /// Which scripted traps touch which actors.
    private var trapContact = TrapContactTracker()

    init(game: any ObjectAnimationWorldHosts) {
        self.game = game
    }

    func advanceTrapContact(_ delta: Float) {
        let streamer = game.streamer
        guard let runtime = game.scripts.runtime else { return }
        var resident: Set<ReferenceKey> = []
        let targets = trapTargets()
        trapContact.beginFrame(targets: targets, delta: delta)
        for reference in streamer.collision.trapReferences {
            guard
                let trap = streamer.referenceEntry(formID: reference)?.key,
                runtime.handlesTrapHits(on: trap)
            else { continue }
            resident.insert(trap)
            let events = trapContact.step(
                trap: trap, bodies: streamer.collision.trapBodies(of: reference),
                targets: keyed(targets, for: trap)
            )
            let isHeld = game.playerGrab.grabReadout.held == reference.rawValue
            for event in events {
                switch event {
                case let .start(target, hit):
                    runtime.queueTrapHit(Self.report(hit, .start, on: target), on: trap)
                case let .again(target, hit):
                    runtime.queueTrapHit(
                        Self.report(hit, .again, on: target, isInitial: !isHeld), on: trap
                    )
                case let .stop(target):
                    runtime.queueTrapHitStop(target: target, on: trap)
                }
            }
        }
        trapContact.retain(resident)
    }

    private static func report(
        _ hit: TrapHitDetails, _ moment: PapyrusTrapHit.Moment, on target: ReferenceKey,
        isInitial: Bool = false
    ) -> PapyrusTrapHit {
        PapyrusTrapHit(
            target: target, moment: moment, velocity: hit.velocity, position: hit.position,
            material: hit.material, motionType: hit.motionNumber, isInitial: isInitial
        )
    }

    /// A trap whose activator has a `KNAM` counts only actors with the keyword.
    func keyed(
        _ all: [TrapContactTarget], for trap: ReferenceKey
    ) -> [TrapContactTarget] {
        guard let keyword = game.streamer.placedRecords?.activatorKeyword(for: trap) else {
            return all
        }
        return all.filter { game.aiWorld.furnitureActorHasKeyword($0.key, keyword) }
    }

    private func trapTargets() -> [TrapContactTarget] {
        let knockdowns = game.ragdoll.knockdowns
        var targets = game.actorWorld.combatActors().filter { !$0.isDead }.map {
            TrapContactTarget(
                key: $0.key, feet: $0.feet, capsule: $0.capsule,
                isCapsuleActive: !knockdowns.isKnockedDown($0.key)
            )
        }
        if
            !game.ragdoll.playerDeath.phase.isDead,
            let feet = game.gameSession?.locomotion.status.feetPosition
        {
            targets.append(TrapContactTarget(
                key: .player, feet: feet, capsule: .standard,
                isCapsuleActive: !knockdowns.isKnockedDown(.player)
            ))
        }
        return targets
    }
}
