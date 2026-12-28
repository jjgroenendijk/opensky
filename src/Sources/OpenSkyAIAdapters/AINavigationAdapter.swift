public import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyNavigation
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AINavigationAdapter` reads from the session.
@MainActor
public protocol AINavigationHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var crime: any CrimePort { get }
    var factions: any FactionPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magicWorld: any MagicWorldPort { get }
    var npcAnimation: any NPCAnimationPort { get }
    var scripts: any ScriptPort { get }
    var animationClips: ActorClipLoader? { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
}

/// Part of `AIWorldAdapter`, over its own narrow host.
public struct AINavigationAdapter {
    public let game: any AINavigationHost
}

extension AINavigationAdapter {
    /// The rider's root sits on this node of the horse skeleton (docs/skyrim/world/vehicles.md).
    public static let saddleBone = "SaddleBone"

    /// The link to a horse of a placed actor, `ACHR` `XHOR`
    /// (docs/skyrim/formats/placed-references.md).
    func horseLink(of rider: ReferenceKey) -> FormID? {
        game.streamer.placedRecords?.entry(for: rider)?.placedActor?.details.links["XHOR"]
    }

    func linkedHorse(of rider: ReferenceKey) -> ReferenceKey? {
        guard
            let raw = horseLink(of: rider), let resolver = game.scripts.bridge?.formIDResolver
        else { return nil }
        return ReferenceKey.resolve(raw, using: resolver)
    }

    func seat(_ rider: ReferenceKey, on horse: ReferenceKey) -> Bool {
        guard game.vehicleWorld.vehicles.seat(rider, on: horse, bone: Self.saddleBone) else {
            return false
        }
        _ = game.streamer.stopActor(rider)
        game.npcAnimation.ride(rider, on: horse)
        return true
    }

    public func dismountPackageActor(_ rider: ReferenceKey, atOnce: Bool) {
        game.vehicleWorld.dismount(rider, atOnce: atOnce)
    }

    public func packageRide(of rider: ReferenceKey) -> PackageRide {
        guard !game.vehicleWorld.isGettingOn(rider) else {
            return vehicleCarrier(of: rider) == nil ? .gettingReady : .gettingOn
        }
        guard !game.vehicleWorld.isGettingOff(rider) else { return .gettingOff }
        return vehicleCarrier(of: rider) == nil ? .over : .riding
    }

    public func vehicleCarrier(of actor: ReferenceKey) -> ReferenceKey? {
        game.vehicleWorld.vehicles.core.links[actor]?.carrier
    }

    var camera: AICameraPose? {
        game.gameSession.map {
            AICameraPose(position: $0.freeFlyCamera.position, forward: $0.freeFlyCamera.forward)
        }
    }

    public func actorCandidates() -> [AIActorCandidate] {
        game.actorWorld.combatActors().map {
            AIActorCandidate(key: $0.key, name: $0.name, feet: $0.feet)
        }
    }

    public func nearestCollisionHit(ray: InteractionRay) -> InteractionRayHit? {
        game.streamer.nearestCollisionHit(ray: ray)
    }

    public func residentActor(for reference: FormID) -> ReferenceKey? {
        game.streamer.residentActorEntries().first { $0.formID == reference }?.key
    }

    public func moveActor(_ actor: ReferenceKey, to point: SIMD3<Float>) -> NPCMoveCommandResult {
        game.streamer.actors.moveActor(actor, to: point)
    }

    public func stopActor(_ actor: ReferenceKey) -> Bool {
        game.streamer.stopActor(actor)
    }

    public func isHostile(_ actor: ReferenceKey) -> Bool {
        game.factions.hostility(of: actor) == .hostile
    }

    public func setHostile(_ hostile: Bool, actor: ReferenceKey) {
        game.factions.setHostility(hostile ? .hostile : .neutral, on: actor)
    }

    var animationClips: ActorClipLoader? {
        game.animationClips
    }
}
