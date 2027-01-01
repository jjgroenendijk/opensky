// Places a seated or standing actor and the player at a furniture pose.

import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension AISeatingAdapter {
    public var poses: Poses {
        Poses(owner: self, game: game)
    }

    public struct Poses {
        let owner: AISeatingAdapter
        let game: any AISeatingHost

        /// A teleport, a cell change, a fall, or the death of the seated or rising player ends
        /// the seat.
        func releaseMovedPlayer() {
            let seated = game.furniture.occupancies[.player]
            guard
                let occupancy = seated ?? game.furniture.exits[.player],
                let gameSession = game.gameSession
            else { return }
            let feet = gameSession.walkController.feetPosition
            guard
                game.ragdoll.knockdowns.isKnockedDown(.player)
                || isDead(.player)
                || owner.furnitureSeats(of: occupancy.seat.furniture) == nil
                || simd_distance(feet, occupancy.seat.seat.position) > AISeatingAdapter
                .seatLeaveDistance
            else { return }
            release(.player, from: occupancy, wasSeated: seated != nil)
            gameSession.playerSeat = nil
        }

        /// The same for an NPC that sits or gets up. It gives up its furniture when it
        /// unloads, is disabled, falls, dies, or is moved, or when the furniture is gone
        /// (docs/skyrim/ai/ai-process-levels.md).
        func releaseMovedActors() {
            let seated = game.furniture.occupancies
            let used = seated.merging(game.furniture.exits) { seat, _ in seat }
            for (actor, occupancy) in used where actor != .player && hasLost(actor, occupancy) {
                release(actor, from: occupancy, wasSeated: seated[actor] != nil)
            }
        }

        /// An idle played over the seat may carry the root away, which ends nothing.
        private func hasLost(_ actor: ReferenceKey, _ occupancy: FurnitureOccupancy) -> Bool {
            guard
                let observed = game.actorWorld.combatActor(key: actor), !observed.isDead,
                !game.ragdoll.knockdowns.isKnockedDown(actor),
                game.worldState.component(ReferenceEnableState.self, for: actor)?
                    .isEnabled != false,
                owner.furnitureSeats(of: occupancy.seat.furniture) != nil
            else { return true }
            return !game.furniture.isDisplaced(actor) && simd_distance(
                observed.feet, occupancy.seat.seat.root
            ) > AISeatingAdapter.seatLeaveDistance
        }

        func furnitureChange(of actor: ReferenceKey) -> FurnitureUse.SitState? {
            // A bed reads as used while its entry idle loads, but the actor still gets on.
            guard !game.idleWorld.idles.isEntryLoading(actor) else { return .readyToSit }
            let use = game.idleWorld.idles.furnitureResolution.uses[actor]
            guard use?.isRefused != true else { return .loading }
            return switch use?.sitState {
            case .loading, .readyToSit: .readyToSit
            case .readyToStand: .readyToStand
            default: nil
            }
        }

        /// Takes the actor off its seat with no exit clip.
        func leaveAtOnce(_ actor: ReferenceKey) {
            let seated = game.furniture.occupancies[actor]
            guard let occupancy = seated ?? game.furniture.exits[actor] else { return }
            release(actor, from: occupancy, wasSeated: seated != nil)
        }

        private func release(
            _ actor: ReferenceKey, from occupancy: FurnitureOccupancy, wasSeated: Bool
        ) {
            game.furniture.vacate(actor)
            owner.holdAssociatedSpell(of: occupancy.seat.seat, on: actor, while: false)
            // No exit idle plays for a dead actor
            // (docs/skyrim/world/furniture.md#killed-on-a-seat).
            if !isDead(actor) {
                game.idleWorld.idles.leaveFurniture(actor, exit: .instant)
            }
            game.idleWorld.idles.forgetFurniture(actor)
            if wasSeated {
                game.scripts.runtime?.queueFurnitureEvent(
                    sitting: false, actor: actor, furniture: occupancy.seat.furniture
                )
            }
        }

        private func isDead(_ actor: ReferenceKey) -> Bool {
            game.actorWorld.combatActor(key: actor)?.isDead == true
                || game.worldState.delta(for: actor)?
                .component(ActorDeathState.self)?.isDead == true
        }

        public func moveFurnitureActor(_ actor: ReferenceKey, to pose: FurniturePose) {
            if actor == .player {
                if let gameSession = game.gameSession {
                    seatPlayer(at: pose, gameSession: gameSession)
                }
            } else {
                game.streamer.restActor(actor, at: ReferenceTransformOverride(
                    position: pose.root, rotation: SIMD3(0, 0, pose.heading)
                ))
            }
        }

        /// The body's root goes on the pose and the eye on the idle's head bone.
        private func seatPlayer(at pose: FurniturePose, gameSession: any GameSessionPort) {
            let root = MatrixMath.placement(
                position: pose.root, rotation: SIMD3(0, 0, pose.heading), scale: 1
            )
            let head = game.idleWorld.idles.idleBone(
                of: .player,
                named: DialogueCamera.headBoneName
            )
            gameSession.seatPlayer(at: root, head: head)
        }

        /// An NPC activates the seat, so its scripts get `OnActivate`. The player's own
        /// activation already did. The frame step carries both onto the seat.
        public func placeSeated(_ actor: ReferenceKey, in occupancy: FurnitureOccupancy) {
            let seat = occupancy.seat
            let use = FurnitureUse(
                sitState: .readyToSit,
                animationType: UInt32(seat.seat.animationType),
                entry: UInt32(occupancy.entry) << 16,
                furniture: seat.furniture
            )
            if occupancy.isInstant, !game.idleWorld.idles.enterFurnitureInstantly(actor, use: use) {
                game.furniture.vacate(actor)
                return
            }
            if occupancy.isInstant {
                moveFurnitureActor(actor, to: seat.seat.seatedPose)
            }
            if actor != .player {
                game.scripts.bridge?.activate(seat.furniture, by: actor, togglesOpen: false)
            }
            owner.holdAssociatedSpell(of: seat.seat, on: actor, while: true)
            if !occupancy.isInstant {
                game.idleWorld.idles.enterFurniture(actor, use: use)
            }
            game.scripts.runtime?.queueFurnitureEvent(
                sitting: true, actor: actor, furniture: seat.furniture
            )
        }

        public func placeStanding(
            _ actor: ReferenceKey, from occupancy: FurnitureOccupancy, exit: FurnitureExit?
        ) {
            owner.holdAssociatedSpell(of: occupancy.seat.seat, on: actor, while: false)
            if let exit {
                game.idleWorld.idles.leaveFurniture(actor, exit: exit)
            }
            game.scripts.runtime?.queueFurnitureEvent(
                sitting: false, actor: actor, furniture: occupancy.seat.furniture
            )
        }

        func repeatExit(of actor: ReferenceKey) {
            game.idleWorld.idles.leaveFurniture(actor, exit: .quick)
        }

        public func furnitureMotion(of actor: ReferenceKey) -> FurnitureMotionSample? {
            guard let playing = game.idleWorld.idles.rootMotion(of: actor) else { return nil }
            let (motion, elapsed) = playing
            var sample = FurnitureMotionSample(
                ClipTrack(motion, scale: owner.clipScale(of: actor)), elapsed: elapsed
            )
            sample.isSeatClip = game.idleWorld.idles.playsSeatIdle(actor)
            return sample
        }

        func furnitureInstantExit(of actor: ReferenceKey) -> ClipTrack? {
            game.idleWorld.idles.instantExitMotion(of: actor)
                .map { ClipTrack($0, scale: owner.clipScale(of: actor)) }
        }

        /// The player walks on from `pose`, facing its way; an NPC's package walks it on.
        public func finishStanding(_ actor: ReferenceKey, at pose: FurniturePose) {
            guard actor == .player, let gameSession = game.gameSession else {
                moveFurnitureActor(actor, to: pose)
                return
            }
            gameSession.playerSeat = nil
            gameSession.placePlayerFeet(at: pose.root)
            if gameSession.movementMode == .walk {
                gameSession.freeFlyCamera.yaw = NPCYawMath.yaw(fromHeading: pose.heading)
            }
        }
    }
}

extension AISeatingAdapter {
    func placeSeated(_ actor: ReferenceKey, in occupancy: FurnitureOccupancy) {
        poses.placeSeated(actor, in: occupancy)
    }

    func placeStanding(
        _ actor: ReferenceKey, from occupancy: FurnitureOccupancy, exit: FurnitureExit?
    ) {
        poses.placeStanding(actor, from: occupancy, exit: exit)
    }

    func furnitureMotion(of actor: ReferenceKey) -> FurnitureMotionSample? {
        poses.furnitureMotion(of: actor)
    }

    func moveFurnitureActor(_ actor: ReferenceKey, to pose: FurniturePose) {
        poses.moveFurnitureActor(actor, to: pose)
    }

    func finishStanding(_ actor: ReferenceKey, at pose: FurniturePose) {
        poses.finishStanding(actor, at: pose)
    }
}

extension AISeatingAdapter {
    /// The knock state ends with the `GetUpEnd` of the get-up clip.
    func actorLies(_ actor: ReferenceKey) -> Bool {
        game.ragdoll.knockdowns.knockedState(of: actor) != .standing
    }
}
