// The streamer hooks that move NPCs: where a walk persists and settles, the body shapes
// and speeds the walker reads, and the hand-off between cells.

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// The cell streamer's NPC movement hooks, so a test can register them on a stand-in.
protocol NPCMovementHooks {
    var onNPCMovementPersist: ((NPCMovementPersistence) -> Void)? { get nonmutating set }
    var onNPCCellHandoff: ((NPCMovementPersistence) -> Void)? { get nonmutating set }
    var onNPCDoorCrossing: ((ReferenceKey, FormID) -> Void)? { get nonmutating set }
    var onNPCLocomotionDrive: ((NPCLocomotionDriveUpdate) -> Void)? { get nonmutating set }
    var onNPCLanding: ((ReferenceKey, WalkLanding) -> Void)? { get nonmutating set }
    var npcStandingActors: (() -> [NPCNeighbour])? { get nonmutating set }
    var npcMovementSpeeds: ((ReferenceKey) -> ActorMovementSpeeds)? { get nonmutating set }
    var npcBodyHalfExtents: ((ReferenceKey) -> SIMD3<Float>?)? { get nonmutating set }
    var npcHeightScale: ((ReferenceKey) -> Float)? { get nonmutating set }
    var npcBodySizing: ((ReferenceKey) -> ActorBodySizing)? { get nonmutating set }
    var npcIsImmobile: ((ReferenceKey) -> Bool)? { get nonmutating set }
    var npcNeverOpensDoors: ((ReferenceKey) -> Bool)? { get nonmutating set }
    var npcAvoidsRoads: ((ReferenceKey) -> Bool)? { get nonmutating set }
    var npcWater: ((ReferenceKey) -> NavigationWaterAccess)? { get nonmutating set }
    var npcDoorRules: ((ReferenceKey, [FormID], Bool) -> NavigationDoorRules)? {
        get nonmutating set
    }
    var npcUseDoor: ((ReferenceKey, FormID) -> Void)? { get nonmutating set }
    var npcAngularTolerance: ((ReferenceKey) -> Float?)? { get nonmutating set }
    var npcDoorTrips: NPCDoorTripHooks? { get nonmutating set }
    associatedtype Rebuilds: NPCCellRebuilds
    /// Held weakly by the cell handoff, so the hooks do not keep the streamer alive.
    var cellStreamer: Rebuilds { get }
}

/// Where an actor is drawn, and the rebuild of a cell it left.
protocol NPCCellRebuilds: AnyObject {
    func cellLocation(of key: ReferenceKey) -> CellSceneLocation?
    func requestRebuild(of location: CellSceneLocation)
}

extension CellStreamer.ActorSteps: NPCMovementHooks {}

extension CellStreamer: NPCCellRebuilds {}

/// Registers the NPC movement hooks of one session.
struct AINPCMovementSteps {
    let hosts: any AIWorldHosts

    private func registerBodyShapes(on streamer: any NPCMovementHooks) {
        guard let bounds = AIRecordReads(game: hosts).bodyBoundsLoader() else { return }
        streamer.npcBodyHalfExtents = { [weak hosts] actor in
            guard let skeleton = hosts?.effectsWorld.race(of: actor)?.maleSkeletonPath else {
                return nil
            }
            _ = bounds.drain()
            switch bounds.state(of: ActorGraphCore.projectPath(modelPath: skeleton)) {
            case let .ready(halfExtents): return halfExtents
            case .failed: return LongBodyShape.missingBoundHalfExtents
            case .loading: return nil
            }
        }
    }

    /// An actor's height times its race's height, after its leveled template roll.
    private func registerHeights(on streamer: any NPCMovementHooks) {
        streamer.npcHeightScale = { [weak hosts] actor in
            guard
                let hosts,
                let base = hosts.streamer.residents.residentActorEntry(key: actor)?
                    .placedActor?.base,
                let baselines = hosts.aiRecords?.actorValueBaselines,
                let resolver = baselines.resolver
            else { return 1 }
            let roll = hosts.worldState.leveledRoll(of: actor, base: base, with: baselines.leveling)
            return ActorIdentityRecords(resolver: resolver).heightScale(ofBase: base, roll: roll)
        }
    }

    /// Which parts of an actor's shape grow with its scale: a creature's all do, and so do a
    /// player's in a beast form.
    static func bodySizing(hosts: any AIWorldHosts) -> (ReferenceKey) -> ActorBodySizing {
        { [weak hosts] actor in
            guard let hosts, let holder = hosts.actorWorld.actorValueHolder(for: actor) else {
                return .creature
            }
            return ActorBodySizing(
                isPerson: hosts.magicWorld.actorHasKeyword(ActorTypeKeyword.npc, on: holder),
                isChildRace: hosts.effectsWorld.race(of: actor)?.flags.contains(.child) == true
            )
        }
    }

    private func registerMovementTypes(on streamer: any NPCMovementHooks) {
        let settings = hosts.aiRecords.map { MovementSpeedSettings.resolve(store: $0.gameSettings) }
            ?? .vanilla
        streamer.npcMovementSpeeds = { [weak hosts] actor in
            hosts.map { AINPCSpeedReads(hosts: $0, settings: settings).speeds(of: actor) }
                ?? ActorMovementSpeeds()
        }
    }

    func register(on streamer: any NPCMovementHooks) {
        CellHandoffs.register(on: streamer, hosts: hosts)
        streamer.npcStandingActors = { [weak hosts] in
            hosts.map { AIBumpsAdapter(game: $0).standingActors() } ?? []
        }
        registerBodyShapes(on: streamer)
        registerHeights(on: streamer)
        streamer.npcBodySizing = Self.bodySizing(hosts: hosts)
        DoorChecks.register(on: streamer, hosts: hosts)
        DoorTrips.register(on: streamer, hosts: hosts)
        RaceRules.register(on: streamer, hosts: hosts)
        registerMovementTypes(on: streamer)
    }
}

extension AINPCMovementSteps {
    /// The walk rules a race's flags and the current package set.
    enum RaceRules {
        static func register(on streamer: any NPCMovementHooks, hosts: any AIWorldHosts) {
            streamer.npcIsImmobile = { [weak hosts] actor in
                guard let hosts else { return false }
                return hosts.magic.isArriving(actor)
                    || hosts.effectsWorld.race(of: actor)?.flags.contains(.immobile) == true
            }
            streamer.npcNeverOpensDoors = { [weak hosts] actor in
                hosts?.effectsWorld.race(of: actor)?.flags.contains(.neverOpensDoors) ?? false
            }
            streamer.npcWater = { [weak hosts] actor in
                guard let hosts, let race = hosts.effectsWorld.race(of: actor) else {
                    return .walksAndSwims
                }
                let phase = hosts.combat.loop?.phase(of: actor)
                let package = hosts.packages.runtime?.currentPackage(for: actor)?.package
                return ActorWaterRule.access(
                    race: race.flags,
                    packageAllowsSwimming: package?.general.flags.contains(.allowsSwimming) == true,
                    isFighting: hosts.combat.loop?.actsInFight(actor) == true,
                    isFleeing: phase == .fleeing
                )
            }
            streamer.npcAvoidsRoads = { [weak hosts] actor in
                hosts?.effectsWorld.race(of: actor)?.flags.contains(.avoidsRoads) ?? false
            }
            streamer.npcAngularTolerance = { [weak hosts] actor in
                hosts?.effectsWorld.race(of: actor)?.details.properties?.angularTolerance
            }
        }
    }

    /// Where a walk persists and settles, and how a walker moves between cells.
    enum CellHandoffs {
        static func register(on streamer: any NPCMovementHooks, hosts: any AIWorldHosts) {
            let worldState = hosts.worldState
            streamer.onNPCMovementPersist = { [weak hosts] persistence in
                worldState.set(persistence.transform, for: persistence.actor, in: persistence.cell)
                hosts?.packages.movementSettled(
                    actor: persistence.actor,
                    reason: persistence.reason
                )
                hosts?.followerCommands
                    .movementSettled(actor: persistence.actor, reason: persistence.reason)
            }
            // A walker drawn by the cell it left would vanish when that cell unloads, so
            // it moves into the cell it entered, and the cell it left drops it.
            let cells: any NPCCellRebuilds = streamer.cellStreamer
            streamer.onNPCCellHandoff = { [weak hosts, weak cells] persistence in
                guard let cell = persistence.cell, let cells else { return }
                let drawing = cells.cellLocation(of: persistence.actor)
                hosts?.scripts.bridge?.relocate(persistence.actor, to: cell)
                if let drawing, drawing != cell {
                    cells.requestRebuild(of: drawing)
                }
            }
            streamer.onNPCDoorCrossing = { [weak hosts, weak cells] actor, door in
                guard let hosts, let cells else { return }
                NPCDoorTravel(hosts: hosts).cross(actor, door: door, cells: cells)
            }
            hosts.streamer.registerCellAttached(.lockList) { [weak hosts] attachment in
                guard let hosts, attachment.isFirstIntegration else { return }
                CellLockLists(
                    worldState: hosts.worldState, streamer: hosts.streamer,
                    bridge: hosts.scripts.bridge
                ).lockOnLoad(attachment.scene)
            }
            streamer.onNPCLocomotionDrive = { [weak hosts] update in
                hosts?.actorGraphWorld.drive(update)
                hosts?.npcAnimation.drive(update)
            }
            streamer.onNPCLanding = { [weak hosts] actor, landing in
                hosts?.combat.applyFall(height: landing.height, speed: landing.speed, to: actor)
            }
        }
    }
}
