// App side of the object behaviour graphs, the sequence doors, and the node controllers:
// hands the coordinators the resident objects, steps them in the world update, and
// answers Papyrus. The rules live in `ObjectBehaviorCoordinator`, `SequenceDoorCoordinator`,
// and `NodeControllerCoordinator` (docs/skyrim/animation/object-animation.md).

import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
public import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyObjectAnimation
import OpenSkyRendering
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `ObjectAnimationWorldAdapter` reads from the session. `GameViewController` conforms.
/// What the trap contact and `HitShader` steps read beside `ObjectAnimationWorldHost`.
@MainActor
public protocol ObjectTrapContactHost: AnyObject, SendableMetatype {
    var aiWorld: any AIWorldPort { get }
    var combatWorld: any CombatWorldPort { get }
    var playerGrab: any PlayerGrabPort { get }
    var ragdoll: any RagdollPort { get }
}

/// Every host an `ObjectAnimationWorldAdapter` reads, all one object.
public typealias ObjectAnimationWorldHosts = ObjectAnimationWorldHost & ObjectTrapContactHost

/// What `ObjectAnimationWorldAdapter` reads from the session. `GameViewController` conforms.
public protocol ObjectAnimationWorldHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var containerMenu: any ContainerMenuPort { get }
    var effectGraphs: any EffectGraphPort { get }
    var objectBehaviors: any ObjectBehaviorPort { get }
    var sequenceDoors: any SequenceDoorPort { get }
    var nodeControllers: any NodeControllerPort { get }
    var audioFileSystem: (any GameFileSource)? { get }
    var gameSession: (any GameSessionPort)? { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

public final class ObjectAnimationWorldAdapter {
    public let game: any ObjectAnimationWorldHosts
    public var objects: any ObjectBehaviorPort {
        game.objectBehaviors
    }

    public var doors: any SequenceDoorPort {
        game.sequenceDoors
    }

    /// Answers the scheduler did not take yet, because the waiting call was not
    /// queued when its event fired. Retried each frame.
    private var pendingAnswers: [UInt64: Bool] = [:]
    /// The load doors stored as open. A door whose cell unloads meanwhile is closed too.
    private var openedLoadDoors: [FormID: OpenedDoor] = [:]
    private typealias OpenedDoor = (entry: RuntimeReferenceEntry, cell: CellSceneLocation?)
    private lazy var trapContact = ObjectTrapContactStep(game: game)

    /// The streamer's animated parts. The composition root sets these, so the host stays port-only.
    public var animatedObjects: () -> [CellAnimatedObject] = { [] }
    public var sequenceDoors: () -> [CellSequenceDoor] = { [] }
    public var nodeAnimations: () -> [CellNodeAnimation] = { [] }
    public var attachedReferences: () -> [CellAttachedReference] = { [] }
    private var follower = AttachedReferenceFollower()
    public private(set) var attachedMoves: [UInt32: AttachedReferenceMove] = [:]

    public init(game: any ObjectAnimationWorldHosts) {
        self.game = game
    }

    func advance(_ delta: Float) {
        objects.sync()
        objects.tick(deltaTime: delta)
        run(doors.sync())
        run(doors.tick(deltaTime: delta))
        flagOpenDoors()
        game.nodeControllers.sync()
        game.nodeControllers.tick(deltaTime: delta)
        moveAttachedReferences()
        game.streamer.poseMovingCollision(
            bones: { [objects] in objects.boneMatrices(of: $0) },
            childMove: { [attachedMoves] in attachedMoves[$0]?.delta }
        )
        trapContact.advanceTrapContact(delta)
        guard let scheduler = game.scripts.runtime?.scheduler else { return }
        for (token, fired) in pendingAnswers
            where scheduler.answer(token, returning: .boolean(fired))
        {
            pendingAnswers.removeValue(forKey: token)
        }
    }

    /// Carries each attached reference with its parent's attach node, posed by the
    /// parent's graph or its node controllers.
    private func moveAttachedReferences() {
        guard let session = game.gameSession else { return }
        let moves = follower.moves(attachedReferences()) { [objects, game] in
            objects.bone(of: $0, named: $1)?.model
                ?? game.nodeControllers.posedNode(of: $0, named: $1)
        }
        attachedMoves = moves
        guard !moves.isEmpty || !session.instancePoses.attachedMoves.isEmpty else { return }
        session.instancePoses.attachedMoves = moves.mapValues { ($0.parent, $0.delta) }
    }

    /// An object's or an actor's graph wait, answered on the next frame.
    public func answerWait(token: UInt64, fired: Bool) {
        pendingAnswers[token] = fired
    }

    /// Starts the open animation of a used load door. True when its `Open` sequence plays, whose
    /// end starts the fade. A door with only a behaviour graph fades at once.
    public func openLoadDoor(_ door: FormID) -> Bool {
        _ = objects.send("Open", to: door.rawValue)
        guard doors.swingOpen(door.rawValue) else { return false }
        setLoadDoor(door, open: true)
        return true
    }

    /// Whether a load door stands open, so that using it only closes it.
    public func isLoadDoorOpen(_ door: FormID) -> Bool {
        if let code = doors.openStateCode(of: door.rawValue) {
            return code == 1
        }
        return game.streamer.referenceEntry(formID: door)
            .map { game.worldState.resolvedState(for: $0).activation.isOpen } ?? false
    }

    /// A used load door is open in a save only while it opens
    /// (docs/skyrim/world/doors.md#the-open-state-of-a-load-door).
    private func setLoadDoor(_ door: FormID, open: Bool) {
        let resident = game.streamer.referenceEntry(formID: door)
            .map { ($0, game.streamer.cellLocation(of: $0.key)) }
        let stored = openedLoadDoors.removeValue(forKey: door)
        guard let (entry, cell) = resident ?? stored else { return }
        if open {
            openedLoadDoors[door] = (entry, cell)
        }
        var activation = game.worldState.resolvedState(for: entry).activation
        guard activation.isOpen != open else { return }
        activation.isOpen = open
        game.worldState.set(activation, for: entry.key, in: cell)
    }

    public func isLoadDoorMoving(_ door: FormID) -> Bool {
        doors.isLoadDoorMoving(door.rawValue)
    }

    private func reference(of key: ReferenceKey) -> UInt32? {
        game.streamer.referenceEntry(key: key)?.formID.rawValue
    }
}

extension ObjectAnimationWorldAdapter: ObjectBehaviorWorld {
    public func residentAnimatedObjects() -> [CellAnimatedObject] {
        animatedObjects()
    }

    public func objectGraphFired(_ name: String, from reference: UInt32) {
        guard let key = game.streamer.referenceEntry(formID: FormID(reference))?.key else {
            return
        }
        game.gameSession?.animationEvents?.handle(name, from: key)
        game.scripts.runtime?.queueAnimationEvent(sender: key, name: name)
    }

    public func animationWaitFinished(token: UInt64, fired: Bool) {
        answerWait(token: token, fired: fired)
    }
}

/// An object's own graph answers first; an actor's behaviour graph answers otherwise.
extension ObjectAnimationWorldAdapter: PapyrusObjectAnimationBridge {
    private var actorGraphs: any ActorGraphPort {
        game.actorGraphWorld.graphs
    }

    public func playAnimation(_ event: String, on key: ReferenceKey) -> Bool {
        if let reference = reference(of: key), objects.send(event, to: reference) {
            return true
        }
        return actorGraphs.raise(event, on: key)
    }

    public func awaitAnimationEvent(_ event: String, on key: ReferenceKey) -> UInt64? {
        reference(of: key).flatMap { objects.awaitEvent(event, on: $0) }
            ?? actorGraphs.awaitEvent(event, on: key)
    }

    public func animationVariable(_ name: String, on key: ReferenceKey) -> PapyrusValue? {
        let objectValue: BehaviorVariableValue? = reference(of: key).flatMap {
            objects.variable(named: name, on: $0)
        }
        let value = objectValue ?? actorGraphs.variable(named: name, on: key)
        return switch value {
        case let .bool(flag): .boolean(flag)
        case let .int(integer): .integer(integer)
        case let .real(real): .float(real)
        case .quad, nil: nil
        }
    }

    public func setAnimationVariable(
        _ name: String,
        to value: PapyrusValue,
        on key: ReferenceKey
    ) -> Bool {
        let graphValue: BehaviorVariableValue? = switch value {
        case let .boolean(flag): .bool(flag)
        case let .integer(integer): .int(integer)
        case let .float(real): .real(real)
        default: nil
        }
        guard let graphValue else { return false }
        if
            let reference = reference(of: key),
            objects.setVariable(graphValue, named: name, on: reference)
        {
            return true
        }
        return actorGraphs.setVariable(graphValue, named: name, on: key)
    }

    public func playSubGraphAnimation(_ event: String, on actor: ReferenceKey) -> Bool {
        game.effectGraphs.deliver(event, from: actor)
    }

    public func setSubGraphFloatVariable(_ name: String, to value: Float, on actor: ReferenceKey)
        -> Bool
    {
        game.effectGraphs.setSubGraphVariable(value, named: name, on: actor)
    }

    /// A moving door's phase, or 0 for a resident reference that is no activator,
    /// container, or door.
    public func openStateCode(of key: ReferenceKey) -> Int32? {
        guard let reference = reference(of: key) else { return nil }
        if let code = doors.openStateCode(of: reference) {
            return code
        }
        guard
            let interaction = game.streamer.residents
                .residentInteraction(reference: FormID(reference))
        else { return 0 }
        return interaction.action.hasOpenState ? nil : 0
    }

    public func playGamebryoAnimation(
        _ name: String, on key: ReferenceKey, startOver: Bool, easeIn: Float
    ) -> GamebryoSequencePlay {
        guard let reference = reference(of: key) else { return .noModel }
        return game.nodeControllers.playGamebryoSequence(
            name, on: reference, startOver: startOver, easeIn: easeIn
        )
    }
}

extension ObjectAnimationWorldAdapter: SequenceDoorWorld {
    public func residentSequenceDoors() -> [CellSequenceDoor] {
        sequenceDoors()
    }

    public func sequenceDoorWantsOpen(_ door: CellSequenceDoor) -> Bool {
        guard let entry = game.streamer.referenceEntry(formID: FormID(door.reference)) else {
            return false
        }
        switch door.kind {
        case .door, .loadDoor:
            return game.worldState.resolvedState(for: entry).activation.isOpen
        case .containerLid:
            return game.containerMenu.isOpen && game.containerMenu.container?.key == entry.key
        }
    }

    func flagOpenDoors() {
        let open = game.streamer.navigationDoorPieces.filter { door, _ in isNotClosed(door) }
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .map { door, pieces in
                NavigationDoorObstacle(
                    door: door, pieces: pieces, isMinimalUse: isMinimalUse(door)
                )
            }
        if game.streamer.navigationDoorObstacles != open {
            game.streamer.navigationDoorObstacles = open
        }
    }

    /// Open or moving.
    private func isNotClosed(_ door: FormID) -> Bool {
        openState(of: door) != SequenceDoorMotion.Phase.closed.openStateCode
    }

    /// The `GetOpenState` code of a door. One without sequences has only its saved state.
    public func openState(of door: FormID) -> Int32 {
        doors.openStateCode(of: door.rawValue) ?? {
            let isOpen = game.streamer.referenceEntry(formID: door).map {
                game.worldState.resolvedState(for: $0).activation.isOpen
            }
            let phase: SequenceDoorMotion.Phase = isOpen == true ? .open : .closed
            return phase.openStateCode
        }()
    }

    private func isMinimalUse(_ door: FormID) -> Bool {
        game.streamer.referenceEntry(formID: door)?.placedReference.flatMap {
            game.streamer.placedRecords?.doorBase($0.base)
        }?.isMinimalUseDoor == true
    }

    /// A door disabled while it opened moves nobody.
    private func finishLoadDoor(_ door: FormID) {
        setLoadDoor(door, open: false)
        let entry = game.streamer.referenceEntry(formID: door)
        if entry.map({ game.worldState.resolvedState(for: $0).enableState.isEnabled }) == false {
            game.streamer.loadDoorLeft(door)
        } else {
            game.streamer.loadDoorOpened(door)
        }
    }

    func run(_ commands: [SequenceDoorCommand]) {
        for command in commands {
            switch command {
            case let .textKey(name, reference):
                startHitShader(name, reference: reference)
                guard let key = game.streamer.referenceEntry(formID: FormID(reference))?.key
                else { continue }
                game.gameSession?.animationEvents?.handle(name, from: key)
                game.scripts.runtime?.queueAnimationEvent(sender: key, name: name)
            case let .setLeaves(deltas, reference):
                game.streamer.sequenceDoorLeaves[reference] = deltas
            case let .loadDoorOpened(reference):
                finishLoadDoor(FormID(reference))
            case let .loadDoorLeft(reference):
                setLoadDoor(FormID(reference), open: false)
                game.streamer.loadDoorLeft(FormID(reference))
            }
        }
    }
}

extension ObjectAnimationWorldAdapter: NodeControllerWorld {
    public func residentNodeAnimations() -> [CellNodeAnimation] {
        nodeAnimations()
    }

    public var nodeControllerViewer: NIFBillboard.Viewer? {
        game.gameSession.map { NIFBillboard.Viewer(camera: $0.freeFlyCamera) }
    }

    public func referenceKey(of reference: UInt32) -> ReferenceKey? {
        game.streamer.referenceEntry(formID: FormID(reference))?.key
    }

    public func nodeSequencePassed(textKey name: String, reference: UInt32) {
        startHitShader(name, reference: reference)
    }

    /// A `HitShader` key starts `GetHit` on the reference whose model played it.
    func startHitShader(_ name: String, reference: UInt32) {
        guard
            HitShaderKey.matches(name),
            let entry = game.streamer.referenceEntry(formID: FormID(reference)),
            let position = entry.placedReference?.placement.position
            ?? entry.placedActor?.placement.position,
            let player = game.gameSession?.walkController.feetPosition
        else { return }
        let distance = simd_distance(position, player)
        game.combatWorld.startHitShader(on: entry.key, distance: distance)
    }
}

extension ObjectAnimationWorldAdapter: ObjectAnimationWorldPort {}
