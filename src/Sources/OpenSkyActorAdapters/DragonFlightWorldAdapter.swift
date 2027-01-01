// App side of `DragonFlightCoordinator`: which loaded actors fly and how they fight,
// and the streamer hold, graph inputs, and impacts a flight needs. The rules live in
// `DragonFlightRules` (docs/skyrim/world/dragon-flight.md).

public import OpenSkyActorPresentation
import OpenSkyActors
import OpenSkyAIPackages
public import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `DragonFlightWorldAdapter` reads from the session.
@MainActor
public protocol DragonFlightWorldHost: AnyObject, SendableMetatype {
    var actorGraphs: any ActorGraphPort { get }
    var actorWorld: any ActorWorldPort { get }
    var combatWorld: any CombatWorldPort { get }
    var dragonFlight: any DragonFlightPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var mounts: any MountPort { get }
    var packages: any PackagePort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var actorRecords: (any ActorRecordsPort)? { get }
}

public final class DragonFlightWorldAdapter {
    public let game: any DragonFlightWorldHost
    /// The wing dust of a landing approach. The game names no set for the engine's
    /// `FlightLandingEffect`; this is the take-off dust `DragonActorScript` plays.
    public static let landingDustSet = "FXDragonTakeoffImpactSet"

    public let candidatesHost: any DragonFlightCandidatesHost
    let grabBodies: DragonGrabBodiesAdapter

    public var candidates: DragonFlightCandidatesAdapter {
        DragonFlightCandidatesAdapter(
            game: candidatesHost
        )
    }

    public init(
        game: some DragonFlightWorldHost & DragonFlightCandidatesHost & DragonGrabBodiesHost
    ) {
        candidatesHost = game
        grabBodies = DragonGrabBodiesAdapter(game: game)
        self.game = game
    }

    /// `GetFlyingState` of each actor in the air, the player's dragon included.
    public var flyingStates: [ReferenceKey: Int32] {
        var states = game.dragonFlight.flights.mapValues(\.phase.rawValue)
        if let drive = game.mounts.drive, let phase = drive.flight?.phase, phase.isFlying {
            states[drive.mount] = phase.rawValue
        }
        return states
    }

    /// `GetIsFlying`: in the air until its landing is done.
    public func isFlying(_ actor: ReferenceKey) -> Bool {
        if let drive = game.mounts.drive, drive.mount == actor {
            return drive.flight?.phase.isFlying == true
        }
        return game.dragonFlight.phase(of: actor).isFlying
    }

    public func flightMotion(of actor: ReferenceKey) -> DragonFlightMotion? {
        guard isFlying(actor) else { return nil }
        let isHovering: Bool
        var motion: DragonFlightMotion?
        if let drive = game.mounts.drive, drive.mount == actor {
            motion = drive.flight?.motion
            isHovering = drive.flight?.phase == .hovering
        } else {
            motion = game.dragonFlight.flights[actor]?.motion
            isHovering = game.dragonFlight.phase(of: actor) == .hovering
        }
        let settings = dragonFlightSettings
        motion?.turnSpeed = isHovering ? settings.hoverTurnRate : settings.turnRate
        return motion
    }
}

extension DragonFlightWorldAdapter: DragonFlightWorld {
    public var dragonFlightSettings: DragonFlightSettings {
        game.actorRecords?.dragonFlightSettings ?? .standard
    }

    /// The living fliers, and the dead ones still in the air, which crash-land.
    public func dragonFlightCandidates() -> [DragonFlightCandidate] {
        let inAir = game.dragonFlight.flights
        return game.actorWorld.combatActors()
            .filter { ($0.isDead ? inAir[$0.key] != nil : true) && $0.key != .player }
            .filter { game.combatWorld.actorFlies($0.key) }
            .map(candidates.candidate)
    }

    /// Each enabled perch seat in the loaded cells. A seat heading is clockwise from +Y.
    public func dragonPerches() -> [DragonPerch] {
        let streamer = game.streamer
        return streamer.residentInteractions.flatMap { interaction -> [DragonPerch] in
            let seats = interaction.seats.filter { $0.isEnabled && $0.rules.isPerch }
            guard
                !seats.isEmpty,
                let key = streamer.referenceEntry(formID: interaction.reference)?.key
            else { return [] }
            return seats.map { seat in
                DragonPerch(
                    reference: key,
                    feet: seat.root,
                    yaw: NPCYawMath.yaw(fromHeading: seat.heading)
                )
            }
        }
    }

    /// Skyrim.esm `DragonMarker` and `DragonMarkerCrashStrip`. Skyrim.esm is always load
    /// index 0, so these are their load-order FormIDs.
    static let landMarkerBase: UInt32 = 0x0001_38C0
    static let crashMarkerBase: UInt32 = 0x0003_DF55

    public func dragonLandingMarkers() -> [DragonLandingMarker] {
        game.streamer.residentReferenceIndex().sortedEntries().compactMap { entry in
            guard
                let base = entry.placedReference?.base.rawValue,
                base == Self.landMarkerBase || base == Self.crashMarkerBase,
                let state = game.scripts.bridge?.referenceState(for: entry.key),
                state.enableState.isEnabled
            else { return nil }
            return DragonLandingMarker(
                position: state.transform.position, isCrash: base == Self.crashMarkerBase
            )
        }
    }

    public func landingClips(for actor: ReferenceKey, perch: ReferenceKey?) -> [DragonLandingClip] {
        FlightSetup(owner: self).clips(
            DragonFlightGraphNames.landingAction,
            for: actor,
            target: perch
        )
    }

    public func takeOffClips(for actor: ReferenceKey, action: String) -> [DragonLandingClip] {
        FlightSetup(owner: self).clips(action, for: actor, target: nil)
    }

    public func flightMaxHeight(at point: SIMD2<Float>) -> Float? {
        game.streamer.isInterior ? nil : game.streamer.composition.maxHeight(at: point)
    }

    public func holdForFlight(_ actor: ReferenceKey) -> (feet: SIMD3<Float>, yaw: Float)? {
        game.streamer.actors.takeRiddenActor(actor).map { ($0.feetPosition, $0.yaw) }
    }

    public func moveFlying(
        _ actor: ReferenceKey, state: DragonFlightState,
        inputs: [(name: String, value: BehaviorVariableValue)]
    ) {
        // A flying actor stores its pitch as X, negative with the nose up, and banks by
        // its graph only, so Y stays 0.
        let flies = state.phase != .grounded && state.phase != .perched
        game.streamer.steerRiddenActor(
            actor, to: state.feet, yaw: state.yaw,
            flightAngles: flies ? SIMD2(-state.pitch, 0) : .zero
        )
        for (name, value) in inputs {
            game.actorGraphs.setVariable(value, named: name, on: actor)
        }
        game.actorGraphs.setMotion(
            ActorGraphMotion(isMoving: state.speed > ActorGraphMotion.movingSpeed),
            for: actor
        )
    }

    public func enterPerchInstantly(_ actor: ReferenceKey, on perch: DragonPerch) -> Bool {
        game.idleWorld.idles.enterFurnitureInstantly(actor, use: use(of: perch, .loading))
    }

    public func recordPerch(_ actor: ReferenceKey, on perch: DragonPerch?) {
        game.idleWorld.idles.recordFurniture(actor, use: perch.map { use(of: $0, .notSitting) })
    }

    private func use(of perch: DragonPerch, _ sitState: FurnitureUse.SitState) -> FurnitureUse {
        let formID = game.streamer.referenceEntry(key: perch.reference)?.formID
        let seat = game.streamer.residentInteractions
            .first { $0.reference == formID }?.seats.first { $0.rules.isPerch }
        return FurnitureUse(
            sitState: sitState, animationType: UInt32(seat?.animationType ?? 0), entry: 0,
            furniture: perch.reference
        )
    }

    public func leavePerch(_ actor: ReferenceKey) {
        game.idleWorld.idles.leaveFurniture(actor, exit: .instant)
    }

    public func flightReachedPackageTarget(_ actor: ReferenceKey) {
        game.packages.flightArrived(actor)
    }

    public func releaseFromFlight(_ actor: ReferenceKey) {
        game.streamer.releaseRiddenActor(actor)
        game.actorGraphs.setMotion(.still, for: actor)
    }

    public func flightGroundHeight(at point: SIMD2<Float>) -> Float? {
        game.gameSession?.terrainSampler?(point)?.lookupHeight
    }

    public func flightRootTravel(of actor: ReferenceKey, collecting: Bool) -> GraphRootTravel? {
        var travel = game.actorGraphs.takeRootTravel(of: actor, collecting: collecting)
        let graphs = game.actorGraphs
        if
            travel != nil,
            graphs.variable(named: "bSpeedSynced", on: actor)?.boolValue == true,
            let speed = graphs.variable(named: "Speed", on: actor)?.realValue
        {
            let scale = game.streamer.referenceEntry(key: actor)?.placedActor?.scale ?? 1
            travel?.syncedSpeed = speed * scale
        }
        return travel
    }

    public func killHeldDragon(_ actor: ReferenceKey) {
        game.scripts.bridge?.killActor(actor, killer: .player)
    }

    public func flightGraphIsStarting(_ actor: ReferenceKey) -> Bool {
        game.actorGraphs.isStarting(actor)
    }

    public func raiseFlightEvent(_ name: String, on actor: ReferenceKey) {
        game.actorGraphs.raise(name, on: actor)
    }

    public func playLandingDust(_: ReferenceKey, at point: SIMD3<Float>) {
        guard let impact = game.combatWorld.impact(
            dataSetEditorID: Self.landingDustSet,
            material: nil
        )
        else { return }
        game.combatWorld.playImpact(impact, at: point)
    }
}

extension DragonFlightWorldAdapter: DragonFlightWorldPort {}
