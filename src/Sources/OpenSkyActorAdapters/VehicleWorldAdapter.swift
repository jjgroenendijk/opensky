// App side of the vehicle runtime and the actor AI natives: answers their ports
// from the streamer, the world state, the idles, and the packages, and runs the
// vehicle pass in the frame loop. See docs/skyrim/world/vehicles.md.

import Foundation
public import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyTerrain
import OpenSkyWorld
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

/// What `VehicleWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol VehicleWorldHost: AnyObject, SendableMetatype {
    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)?
    var idleWorld: any IdleWorldPort { get }
    var packages: any PackagePort { get }
    var ragdoll: any RagdollPort { get }
    var renderer: (any RendererPort)? { get }
    var gameSession: (any GameSessionPort)? { get }
    var hud: any HUDPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicles: any VehiclePort { get }
    var actorRecords: (any ActorRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

public final class VehicleWorldAdapter {
    public let game: any VehicleWorldHost
    public var vehicles: any VehiclePort {
        game.vehicles
    }

    /// True after `SetPlayerAIDriven(true)`: the player's packages move the player.
    private var isDrivenByScript = false
    /// A feed drives the player too.
    public var isPlayerAIDriven: Bool {
        isDrivenByScript || feeding.current != nil
    }

    let feeding: PlayerFeeding

    let dismounts: RiderDismounts
    let boardings: RiderBoardings

    lazy var crossings = VehicleFollowerCrossings(game: game)
    /// The vehicle seated the player on the last step.
    var ridesPlayer = false
    lazy var seatView = VehicleSeatView(game: game)
    lazy var cartRigs = VehicleCartRigs(game: game)

    init(
        game: any VehicleWorldHost, riders: any RiderDismountHost, feeding: PlayerFeeding
    ) {
        self.game = game
        boardings = RiderBoardings(game: riders)
        dismounts = RiderDismounts(game: riders)
        self.feeding = feeding
    }

    /// Each clip annotation an idle passes.
    public func handleIdleAnimationEvent(_ name: String, from actor: ReferenceKey) {
        // The player's idles run on its graph, whose events arrive through the bridge.
        if actor != .player {
            game.gameSession?.animationEvents?.handle(name, from: actor)
        }
        handleBodyEvent(name, from: actor)
        game.scripts.runtime?.queueAnimationEvent(sender: actor, name: name)
    }

    public func handlePlayerGraphEvent(_ name: String) {
        feeding.handle(event: name, from: .player)
    }

    /// The events that move or kill the actor, from an idle clip or the actor's own
    /// graph: the executionee's chop state raises `KillActor` in the graph.
    public func handleBodyEvent(_ event: String, from actor: ReferenceKey) {
        guard
            let name = game.idleWorld.idles.eventChanges(for: actor).engineEvent(event)
        else { return }
        run(vehicles.animationEvent(name, from: actor))
        run(dismounts.handle(event: name, from: actor))
        boardings.handle(event: name, from: actor)
        feeding.handle(event: name, from: actor)
        let end = game.idleWorld.idles.endKillMoveHold(of: actor, on: name)
        if let kill = KillMoveHoldRules.request(after: end, event: name, unheldKiller: nil) {
            game.scripts.bridge?.killActor(actor, killer: kill.killer)
        }
        if name.caseInsensitiveCompare(IdleCore.decapitateEvent) == .orderedSame {
            game.ragdoll.decapitate(actor)
        }
        if let enabled = CharacterPitchEvents.pitchEnabled(by: name) {
            game.streamer.actors.setCharacterPitch(enabled, of: actor)
        }
    }
}

extension VehicleWorldAdapter: VehicleWorld {
    public func vehiclePose(of key: ReferenceKey) -> ReferenceTransformOverride? {
        if key == .player {
            return game.gameSession.map {
                ReferenceTransformOverride(
                    position: $0.walkController.feetPosition,
                    rotation: SIMD3(0, 0, NPCYawMath.heading(fromYaw: $0.playerYaw))
                )
            }
        }
        return game.streamer.npcTransform(for: key)
            ?? game.scripts.bridge?.placement(of: key)?.state.transform
    }

    public func vehicleFormID(of key: ReferenceKey) -> UInt32? {
        reads.vehicleFormID(of: key)
    }

    public func run(_ commands: [VehicleCommand]) {
        for command in commands {
            switch command {
            case let .publishVehiclePoses(poses, unscaled):
                game.gameSession?.instancePoses.unscaledVehicleRiders = unscaled
                game.gameSession?.instancePoses.vehiclePoses = poses
            case let .publishCarriedPoses(poses): game.streamer.publishCarriedPoses(poses)
            case let .publishLinks(linked):
                game.streamer.publishVehicleLinks(linked)
            case let .placePlayer(pose): placePlayer(at: pose)
            case let .followerMoved(key, pose): vehicleFollowerMoved(key, to: pose)
            case let .followerRests(key, pose): vehicleFollowerRests(key, at: pose)
            case let .followerFalls(key):
                game.streamer.actors.knockActor(key, velocity: .zero)
            case let .riderDrops(key): dismounts.drop(key)
            case let .turnPlayerView(heading): seatView.leaveSeat(heading: heading)
            case .movePartsOfCart, .hangHarness, .carrierHitched: runHarness(command)
            }
        }
    }

    /// The commands of a cart and the horse in front of it.
    private func runHarness(_ command: VehicleCommand) {
        switch command {
        case let .movePartsOfCart(key, moves):
            shapeCart(key)
            reads.movePartsOfCart(key, moves: moves)
        case let .hangHarness(horse, bones): game.actorPlayback(for: horse)?.hangBones(bones)
        case let .carrierHitched(key, pose): hitchCarrier(key, at: pose)
        default: break
        }
    }

    private func shapeCart(_ key: ReferenceKey) {
        guard let formID = vehicleFormID(of: key) else { return }
        game.streamer.actors.setVehicleShapes(vehicles.cartShapes(of: key), for: FormID(formID))
    }

    public func detach(_ follower: ReferenceKey) {
        run(vehicles.detach(follower))
    }

    /// A new or a loaded game ends every ride and hands the player back to the controls.
    public func leaveAllVehicles() {
        RiderReads(host: self).leaveAllVehicles()
    }

    public func placePlayer(at pose: ReferenceTransformOverride) {
        seatView.placePlayer(at: pose)
    }

    public func setSittingRotation(degrees: Float) {
        seatView.setSittingRotation(degrees: degrees)
    }

    public func vehicleFollowerMoved(_ key: ReferenceKey, to pose: ReferenceTransformOverride) {
        crossings.vehicleFollowerMoved(key, to: pose)
    }

    public func vehicleBone(of key: ReferenceKey, named bone: String) -> float4x4? {
        reads.vehicleBone(of: key, named: bone)
    }

    public func vehicleBoneForward(of key: ReferenceKey, named bone: String) -> SIMD3<Float>? {
        game.idleWorld.idles.idleBoneForward(of: key, named: bone)
    }

    public func vehicleHasBone(_ key: ReferenceKey, named bone: String) -> Bool {
        reads.vehicleHasBone(key, named: bone)
    }

    public func vehicleGround(
        at point: SIMD3<Float>,
        excluding vehicles: Set<ReferenceKey>
    ) -> Float? {
        reads.vehicleGround(at: point, excluding: vehicles)
    }

    public func cartRig(of key: ReferenceKey) -> CartRigDefinition? {
        cartRigs.cartRig(of: key)
    }

    public func cartStepWorld(excluding vehicles: Set<ReferenceKey>) -> DynamicStepWorld {
        reads.cartStepWorld(excluding: vehicles)
    }

    public func vehicleRiderTravel(of key: ReferenceKey) -> VehicleRiderTravel? {
        RiderReads(host: self).vehicleRiderTravel(of: key)
    }

    private func hitchCarrier(_ key: ReferenceKey, at pose: ReferenceTransformOverride) {
        game.worldState.set(pose, for: key, in: game.streamer.cellLocation(of: key))
        game.streamer.placeStandingActor(key, at: pose)
    }

    public func vehicleFollowerRests(_ key: ReferenceKey, at pose: ReferenceTransformOverride) {
        guard key != .player else {
            game.gameSession?.playerSeat = nil
            game.gameSession?.placePlayerFeet(at: pose.position)
            return
        }
        let cell = game.streamer.cellLocation(of: key)
        game.worldState.set(pose, for: key, in: cell)
        game.worldState.reset(.vehicleLink, for: key)
        if let formID = vehicleFormID(of: key) {
            game.streamer.actors.setVehicleShapes([], for: FormID(formID))
        }
        game.streamer.restActor(key, at: pose)
    }
}

extension VehicleWorldAdapter: PapyrusActorAIBridge {
    public func placeScriptMoved(_ actor: ReferenceKey, at transform: ReferenceTransformOverride) {
        game.streamer.actors.placeMovedActor(actor, at: transform)
    }

    public func evaluatePackage(_ actor: ReferenceKey) {
        RiderReads(host: self).evaluatePackage(actor)
    }

    public func setVehicle(_ rider: ReferenceKey, vehicle: ReferenceKey?) {
        run(vehicles.setVehicle(rider, vehicle: vehicle))
    }

    public func tether(_ vehicle: ReferenceKey, to horse: ReferenceKey) {
        let commands = vehicles.tow(vehicle, by: horse)
        guard !commands.isEmpty else { return }
        run(commands)
        let cell = game.streamer.cellLocation(of: vehicle)
        game.worldState.set(ReferenceVehicleLink(carrier: horse), for: vehicle, in: cell)
        // Only a build that knows the link draws the cart at its live pose, so its
        // rebuild must not wait behind the first loads of the cells around it.
        if let cell {
            game.streamer.requestUrgentRebuild(of: cell)
        }
    }

    public func playIdle(_ idle: ResolvedFormID, on actor: ReferenceKey) -> Bool {
        reads.playIdle(idle, on: actor)
    }

    public func playIdle(_ idle: ResolvedFormID, on actor: ReferenceKey, with target: ReferenceKey)
        -> Bool
    {
        reads.playIdle(idle, on: actor, with: target)
    }

    public func startFeed(
        _ feed: ActorFeed, by actor: ReferenceKey, on target: ReferenceKey
    ) -> Bool {
        feeding.start(feed, by: actor, on: target)
    }

    public var playerFeed: ActorFeed? {
        feeding.current
    }

    public func isInKillMove(_ actor: ReferenceKey) -> Bool {
        reads.isInKillMove(actor)
    }

    public func linkDependentAnimation(
        _ dependent: ReferenceKey,
        to owner: ReferenceKey,
        linked: Bool
    ) {
        if linked {
            game.idleWorld.idles.addDependent(dependent, of: owner)
        } else {
            game.idleWorld.idles.removeDependent(dependent, of: owner)
        }
    }

    public func setPlayerAIDriven(_ driven: Bool) {
        isDrivenByScript = driven
        if !driven {
            game.gameSession?.playerWalkPath = []
        }
    }
}

extension VehicleWorldAdapter: VehicleWorldPort {}

/// The player's view in a vehicle seat, for `VehicleWorldAdapter`.
final class VehicleSeatView {
    let game: any VehicleWorldHost
    /// The start of the seat idle the player's view was last turned for.
    private var facedIdleStart: Float?
    /// The way the player's seat faces, and the `SetSittingRotation` turn from it.
    private var seatYaw: Float?
    private var sittingRotation: Float = 0

    init(game: any VehicleWorldHost) {
        self.game = game
    }

    /// A head bone pointing straight up or down gives no seat yaw.
    static let uprightForward: Float = 0.001

    /// The player's root sits on the vehicle, as every rider's does. While the player
    /// plays a seat idle, the eye goes to the clip's head bone, so the view sits in the seat.
    func placePlayer(at pose: ReferenceTransformOverride) {
        guard let gameSession = game.gameSession else { return }
        let head = game.idleWorld.idles.idleBone(of: .player, named: DialogueCamera.headBoneName)
        let root = MatrixMath.actorPlacement(
            position: pose.position, rotation: pose.rotation, scale: 1
        )
        gameSession.seatPlayer(at: root, head: head)
        if head != nil {
            faceSeat(root: root)
        }
    }

    /// A new seat idle turns the view the way the seat's head faces, once; the player
    /// may look around after.
    private func faceSeat(root: float4x4) {
        let idles = game.idleWorld.idles
        guard
            let start = idles.idleStart(of: .player), start != facedIdleStart,
            let forward = idles.idleBoneForward(of: .player, named: DialogueCamera.headBoneName)
        else { return }
        facedIdleStart = start
        let world = root * SIMD4(forward, 0)
        guard abs(world.x) + abs(world.y) > Self.uprightForward else { return }
        seatYaw = atan2(world.y, world.x)
        turnSeatView()
    }

    /// `Game.SetSittingRotation` on a cart seat: degrees from the seat's facing, negative
    /// looks left. Standing up resets it, as the game sets it to 0 off a seat.
    func setSittingRotation(degrees: Float) {
        sittingRotation = degrees
        // A cart seat's look is an offset from the eye node, which the call writes.
        if
            case .fixed? = game.vehicles.core.links[.player]?.seat,
            let gameSession = game.gameSession
        {
            gameSession.motion.seatedYawOffset = -FurnitureCoordinator
                .sittingOffset(degrees: degrees)
            return
        }
        turnSeatView()
    }

    /// Off the seat the eye node no longer turns the view, so it takes the body's heading.
    func leaveSeat(heading: Float) {
        game.gameSession?.playerYaw = NPCYawMath.yaw(fromHeading: heading)
    }

    private func turnSeatView() {
        guard
            game.vehicles.core.links[.player] != nil, let seatYaw,
            let gameSession = game.gameSession
        else {
            seatYaw = nil
            sittingRotation = 0
            return
        }
        let offset = FurnitureCoordinator.sittingOffset(degrees: sittingRotation)
        gameSession.playerYaw = seatYaw - offset
    }
}

/// The cells that vehicle followers move between, for `VehicleWorldAdapter`.
final class VehicleFollowerCrossings {
    let game: any VehicleWorldHost
    /// The cell each follower is moving into while its old cell still draws it.
    private var crossings: [ReferenceKey: CellCoordinate] = [:]

    init(game: any VehicleWorldHost) {
        self.game = game
    }

    /// A follower drawn by a cell it left moves into the cell it is now in, so it does
    /// not vanish when the old cell unloads. The old cell drops it.
    func vehicleFollowerMoved(_ key: ReferenceKey, to pose: ReferenceTransformOverride) {
        if let formID = game.streamer.referenceEntry(key: key)?.formID {
            game.streamer.setVehiclePose(VehicleCore.matrix(pose), for: formID)
        }
        let streamer = game.streamer
        guard
            case let .exterior(drawing)? = streamer.cellLocation(of: key)
        else { return }
        let now = CellGridManager.cellCoordinate(for: pose.position)
        guard now != drawing, streamer.composition.cells[now] != nil else {
            crossings[key] = nil
            return
        }
        // Until the rebuild lands, the old cell still draws it: write once per crossing.
        guard crossings[key] != now else { return }
        crossings[key] = now
        game.worldState.set(pose, for: key, in: .exterior(now))
        game.scripts.bridge?.relocate(key, to: .exterior(now))
        streamer.requestRebuild(of: .exterior(drawing))
    }
}

/// The physics parts of each towed cart's model, for `VehicleWorldAdapter`.
final class VehicleCartRigs {
    let game: any VehicleWorldHost
    /// The parts by model path, read off the main actor.
    var rigs: AssetLoader<String, CartRigDefinition?>?

    init(game: any VehicleWorldHost) {
        self.game = game
    }

    func cartRig(of key: ReferenceKey) -> CartRigDefinition? {
        guard
            let rigs, let path = game.streamer.placedRecords?.baseModelPath(for: key),
            case let .ready(definition) = rigs.state(of: path)
        else { return nil }
        return definition
    }
}

/// The bone, ground, wheel, and idle reads of `VehicleWorldAdapter`.
struct VehicleBodyReads {
    let game: any VehicleWorldHost

    func vehicleFormID(of key: ReferenceKey) -> UInt32? {
        game.streamer.referenceEntry(key: key)?.formID.rawValue
    }

    /// The player has no playback, so its bones come from the idle clip it plays.
    func vehicleBone(of key: ReferenceKey, named bone: String) -> float4x4? {
        guard let playback = game.actorPlayback(for: key) else {
            return game.idleWorld.idles.idleBone(of: key, named: bone)
                .map(MatrixMath.translation)
        }
        return game.renderer.flatMap {
            playback.nodeTransform(named: bone, at: $0.animationTime)
        }
    }

    func vehicleHasBone(_ key: ReferenceKey, named bone: String) -> Bool {
        game.actorPlayback(for: key)?.hasBone(named: bone) ?? false
    }

    func vehicleGround(
        at point: SIMD3<Float>,
        excluding vehicles: Set<ReferenceKey>
    ) -> Float? {
        let streamer = game.streamer
        let terrain = streamer.sampleTerrain(at: SIMD2(point.x, point.y))
            .flatMap { $0.isCeiling(over: point.z) ? nil : $0.height }
        let depth = point.z - (terrain ?? point.z - Self.groundSearchDepth) + 1
        guard depth > 0 else { return terrain }
        let query = ShapeSweepQuery.sphere(
            center: point, radius: 1, direction: SIMD3(0, 0, -1), maximumDistance: depth
        )
        // A cart's own collision stays where it was placed, so it is not ground.
        let linked = Set(vehicles.compactMap { streamer.referenceEntry(key: $0)?.formID })
        let shapes = streamer.staticCollisionCandidates(overlapping: query.bounds)
            .filter { !linked.contains($0.reference) }
        let floor = ShapeSweeper.firstHit(query: query, shapes: shapes).map(\.position.z)
        return [terrain, floor].compactMap(\.self).max()
    }

    /// How far below the search point a floor counts where no terrain answers.
    static let groundSearchDepth: Float = 4096

    func cartStepWorld(excluding vehicles: Set<ReferenceKey>) -> DynamicStepWorld {
        let streamer = game.streamer
        let linked = Set(vehicles.compactMap { streamer.referenceEntry(key: $0)?.formID })
        return DynamicStepWorld(staticCandidates: { bounds in
            streamer.staticCollisionCandidates(overlapping: bounds)
                .filter { !linked.contains($0.reference) }
                + streamer.terrainCollisionCandidates(overlapping: bounds)
        })
    }

    func movePartsOfCart(_ key: ReferenceKey, moves: [String: float4x4]) {
        let streamer = game.streamer
        guard
            let formID = vehicleFormID(of: key),
            let vehicle = streamer.residentAnimatedVehicles().first(where: {
                $0.reference == formID
            })
        else { return }
        vehicle.pose.publish(vehicle.rig.pose(moves))
    }

    func playIdle(_ idle: ResolvedFormID, on actor: ReferenceKey) -> Bool {
        playScripted(idle, on: actor, target: nil)
    }

    func playIdle(_ idle: ResolvedFormID, on actor: ReferenceKey, with target: ReferenceKey)
        -> Bool
    {
        playScripted(idle, on: actor, target: target)
    }

    /// The game's refusals, and the graph's answer (docs/skyrim/animation/idle-runtime.md).
    private func playScripted(
        _ idle: ResolvedFormID, on actor: ReferenceKey, target: ReferenceKey?
    ) -> Bool {
        game.idleWorld.idles.playScriptedIdle(
            idle, on: actor, target: target,
            isKnockedDown: game.ragdoll.knockdowns.isKnockedDown(actor)
        ) == nil
    }

    /// The tree's conditions pick the variant, so they are not ignored.
    func playIdle(
        editorID: String,
        on actor: ReferenceKey,
        with target: ReferenceKey
    ) -> Bool {
        let idles = game.idleWorld.idles
        guard let idle = idles.store?.idles.record(editorID: editorID)?.id else { return false }
        return Self.played(
            idles.fireIdle(idle, on: actor, target: target, ignoringConditions: false)
        )
    }

    /// A paired idle the lead's graph refused plays for no seconds; any other chosen idle
    /// plays, now or once its clip loads.
    static func played(_ report: IdleReport?) -> Bool {
        guard let report, report.chosen != nil else { return false }
        return report.source != IdleCoordinator.pairedSource || report.seconds > 0
    }

    func isInKillMove(_ actor: ReferenceKey) -> Bool {
        game.idleWorld.idles.pairedAnimation(of: actor)?.isKillMove == true
    }
}

extension VehicleWorldAdapter {
    var reads: VehicleBodyReads {
        VehicleBodyReads(game: game)
    }
}

extension VehicleWorldAdapter {
    /// Leaves vehicles, reads rider travel, and evaluates packages.
    struct RiderReads {
        let host: VehicleWorldAdapter

        func leaveAllVehicles() {
            let game = host.game
            host.vehicles.reset()
            host.setPlayerAIDriven(false)
            host.feeding.stop()
            host.dismounts.reset()
            host.boardings.reset()
            if host.ridesPlayer {
                game.gameSession?.playerSeat = nil
            }
            host.ridesPlayer = false
            game.hud.setCartMode(false)
        }

        func vehicleRiderTravel(of key: ReferenceKey) -> VehicleRiderTravel? {
            let game = host.game
            guard let (motion, elapsed) = game.idleWorld.idles.rootMotion(of: key)
            else { return nil }
            let time = min(max(elapsed, 0), motion.duration)
            return VehicleRiderTravel(offset: motion.offset(at: time), yaw: motion.yaw(at: time))
        }

        func evaluatePackage(_ actor: ReferenceKey) {
            let game = host.game
            game.packages.evaluate(actor)
        }
    }
}
