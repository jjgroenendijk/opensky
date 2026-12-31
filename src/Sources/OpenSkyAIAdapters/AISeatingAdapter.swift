import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AISeatingAdapter` reads from the session.
@MainActor
public protocol AISeatingHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var crime: any CrimePort { get }
    var furniture: any FurniturePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var magicWorld: any MagicWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `AIWorldAdapter`, over its own narrow host.
public struct AISeatingAdapter {
    public let game: any AISeatingHost
    public let packageMoves: AIPackageMovesAdapter
}

extension AISeatingAdapter {
    public func packageSeat(
        in furniture: ReferenceKey, actor: ReferenceKey, animation: UInt16
    ) -> PackageSeat? {
        game.furniture.reserve(in: furniture, for: actor, animation: animation)
    }

    /// The entry a walk to `seat` leads to, which the actor then takes when it arrives.
    public func packageSeatEntry(
        _ actor: ReferenceKey, into seat: PackageSeat
    ) -> FurnitureEntryChoice {
        guard game.furniture.occupancies[actor]?.seat != seat else { return .noIdle }
        let choice = furnitureEntry(into: seat, for: actor)
        if case let .chosen(entry) = choice {
            game.furniture.planEntry(entry, into: seat, for: actor)
        }
        return choice
    }

    /// Of the entries whose idle passes, the one that starts nearest to the actor.
    public func furnitureEntry(
        into seat: PackageSeat, for actor: ReferenceKey
    ) -> FurnitureEntryChoice {
        let idles = game.idleWorld.idles
        let uses = seat.seat.allowedEntries.map { entry in
            FurnitureUse(
                sitState: .readyToSit, animationType: UInt32(seat.seat.animationType),
                entry: UInt32(entry) << 16, furniture: seat.furniture
            )
        }
        guard let passing = idles.furnitureEntries(actor, uses: uses) else { return .loading }
        let place = furnitureActorPosition(actor) ?? seat.seat.root
        let scale = clipScale(of: actor)
        let entries = passing.map { use, motion in
            (use: use, entry: FurnitureEntry(
                side: UInt16(use.entry >> 16), onto: seat.seat,
                by: motion.map { ClipTrack($0, scale: scale) }
            ))
        }
        let nearest = entries.min {
            simd_distance_squared($0.entry.pose.root, place)
                < simd_distance_squared($1.entry.pose.root, place)
        }
        guard let nearest else {
            idles.planFurniture(actor, uses: [])
            return .noIdle
        }
        idles.planFurniture(actor, uses: [nearest.use])
        return .chosen(nearest.entry)
    }

    /// The scale of the actor, which the travel of its clips grows with.
    func clipScale(of actor: ReferenceKey) -> Float {
        game.streamer.referenceEntry(key: actor)?.placedActor?.scale ?? 1
    }

    public func packageSandboxOffers(
        for actor: ReferenceKey, in request: SandboxSeatRequest
    ) -> [SandboxOffer] {
        let seats = game.furniture.sandboxOffers(for: actor, in: request)
        guard request.usesIdleMarkers else { return seats }
        var area = IdleSearchArea(
            center: request.center, radius: request.radius, height: request.height,
            minimumStep: request.markerStep
        )
        area.isRetest = request.isRetest
        return seats + game.idleWorld.idles.sandboxMarkers(for: actor, in: area)
    }

    public func packageSandboxSeat(
        for actor: ReferenceKey, in furniture: ReferenceKey, index: Int
    ) -> PackageSeat? {
        game.furniture.sandboxSeat(for: actor, in: furniture, index: index)
    }

    /// A package that seats the AI-driven player activates the furniture for it, as its
    /// own activation would. The opening's chopping block waits for that `OnActivate`.
    public func seatPackageActor(
        _ actor: ReferenceKey, in seat: PackageSeat, instantly: Bool
    ) {
        // A dragon's sit is its perch, which the dragon flight lands on.
        guard !packageMoves.packageActorFlies(actor) else { return }
        guard !instantly else {
            game.furniture.sitInstantly(actor, in: seat)
            return
        }
        let isNewSeat = game.furniture.occupancies[actor]?.seat != seat
        guard game.furniture.sit(actor, in: seat) != nil, isNewSeat, actor == .player else {
            return
        }
        game.scripts.bridge?.activate(seat.furniture, by: actor, togglesOpen: false)
    }

    public func packagePlaceLeft(
        _ place: SandboxHeldPlace, by actor: ReferenceKey
    ) -> SandboxPlaceHold {
        guard !game.furniture.isLeavingSeat(actor) else { return .gettingUp }
        let isHeld = switch place {
        case let .seat(seat): game.furniture.holds(seat, actor: actor)
        case let .idleMarker(marker, _): game.idleWorld.idles.keepsMarker(marker, actor: actor)
        }
        return isHeld ? .held : .lost
    }

    /// A dragon lands on its perch, so it does not turn first.
    public func turnPackageActor(
        _ actor: ReferenceKey, toHeading heading: Float, within tolerance: Float
    ) -> Float? {
        guard !packageMoves.packageActorFlies(actor) else { return nil }
        return game.streamer.turnActor(actor, toHeading: heading, within: tolerance)
    }

    public func unseatPackageActor(_ actor: ReferenceKey, from seat: PackageSeat?) {
        game.idleWorld.idles.planFurniture(actor, uses: [])
        if game.actorWorld.combatActor(key: actor)?.isDead == true {
            poses.leaveAtOnce(actor)
        } else if seat != nil, game.furniture.occupancies[actor]?.seat == seat {
            game.furniture.stand(actor)
        } else {
            game.furniture.releaseReservations(of: actor)
        }
    }

    /// Farther than this from the seat, something else moved the seated player away.
    static let seatLeaveDistance: Float = 256

    /// FURN `NAM1` is on the actor while it uses the furniture, as Papyrus `AddSpell` puts
    /// a spell on it. No vanilla record has one.
    func holdAssociatedSpell(
        of seat: FurnitureSeat,
        on actor: ReferenceKey,
        while held: Bool
    ) {
        guard
            let spell = seat.rules.associatedSpell,
            let bridge = game.scripts.bridge,
            let key = bridge.referenceKey(forFormID: spell)
        else { return }
        if held {
            bridge.addSpell(key, to: actor)
        } else {
            bridge.removeSpell(key, from: actor)
        }
    }
}

extension AISeatingAdapter {
    /// The seat `actor` sits in, or nil.
    func actorSeat(_ actor: ReferenceKey) -> PackageSeat? {
        game.furniture.occupancies[actor]?.seat
    }

    public func furnitureSeats(of furniture: ReferenceKey) -> [FurnitureSeat]? {
        let streamer = game.streamer
        guard
            let formID = streamer.referenceEntry(key: furniture)?.formID
        else { return nil }
        return streamer.residentInteraction(reference: formID)?.seats
    }

    public func furnitureActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>? {
        packageMoves.packageActorPosition(actor)
    }

    public func furnitureActorPose(_ actor: ReferenceKey) -> FurniturePose? {
        game.actorWorld.combatActor(key: actor)
            .map { FurniturePose(root: $0.feet, heading: $0.heading) }
    }

    /// A crafting station: its furniture names a workbench type. A chair names none.
    public func furnitureIsSpecial(_ furniture: ReferenceKey) -> Bool {
        let streamer = game.streamer
        guard
            let formID = streamer.referenceEntry(key: furniture)?.formID
        else { return false }
        let station = streamer.residentInteraction(reference: formID)?.station
        return (station?.workbench.benchType ?? WorkbenchType.none) != WorkbenchType.none
    }

    /// Furniture takes an owner only from itself, as the crime rules read it.
    public func furnitureOwnerAllows(_ actor: ReferenceKey, _ furniture: ReferenceKey) -> Bool {
        let owner = game.crime.crimeOwner(of: furniture)
        if case .forbidden = game.crime.crimeActor(actor).verdict(on: owner) {
            return false
        }
        return true
    }

    /// The Energy of the actor record's AI data, which no spell or script changes.
    public func actorEnergy(_ actor: ReferenceKey) -> Float? {
        guard
            let holder = game.actorWorld.actorValueHolder(for: actor),
            let index = ActorValueIdentity.index(named: "Energy")
        else { return nil }
        return game.actorValues.runtime?.baseline(of: holder).general[index]
    }

    public func furnitureActorTraits(_ actor: ReferenceKey) -> FurnitureActorTraits {
        guard
            let holder = game.actorWorld.actorValueHolder(for: actor),
            let values = game.actorValues.runtime
        else { return FurnitureActorTraits() }
        return FurnitureActorTraits(
            isChild: values.baseline(of: holder).isChild,
            isDragon: game.magicWorld.actorHasKeyword(ActorTypeKeyword.dragon, on: holder)
        )
    }

    /// The keywords of the actor's base and reference, as the Papyrus `HasKeyword` reads
    /// them, and of its race: `ActorTypeNPC` is a race keyword.
    public func furnitureActorHasKeyword(_ actor: ReferenceKey, _ keyword: FormID) -> Bool {
        guard
            let bridge = game.scripts.bridge,
            let keywordKey = bridge.referenceKey(forFormID: keyword)
        else { return false }
        if bridge.formHasKeyword(actor, keyword: keywordKey) == true {
            return true
        }
        guard
            let holder = game.actorWorld.actorValueHolder(for: actor),
            let race = game.actorValues.runtime?.baseline(of: holder).race,
            let raceKey = bridge.referenceKey(forFormID: race)
        else { return false }
        return bridge.formHasKeyword(raceKey, keyword: keywordKey) == true
    }

    public func furnitureExitIsLoading(_ actor: ReferenceKey) -> Bool {
        game.idleWorld.idles.isExitLoading(actor)
    }

    public func residentFurniture() -> [ReferenceKey] {
        let streamer = game.streamer
        return streamer.residentInteractions.filter { !$0.seats.isEmpty }.compactMap {
            streamer.referenceEntry(formID: $0.reference)?.key
        }
    }

    /// Only the first-person view turns, as the Creation Kit wiki says of `SetSittingRotation`.
    public func turnSeatedPlayerView(toYaw yaw: Float) {
        guard let gameSession = game.gameSession, gameSession.movementMode == .walk else { return }
        gameSession.freeFlyCamera.yaw = yaw
    }
}

extension AISeatingAdapter {
    public func playerAskedToStand() {
        game.furniture.stand(.player)
    }
}

extension AISeatingAdapter {
    public func isFurnitureInUse(
        _ furniture: ReferenceKey,
        marker: Int?,
        ignoringReserved: Bool
    ) -> Bool {
        game.furniture.isInUse(furniture, marker: marker, ignoringReserved: ignoringReserved)
    }

    public func isPlayerUsing(_ furniture: ReferenceKey) -> Bool {
        game.furniture.occupancies[.player]?.seat.furniture == furniture
    }

    public func setSittingRotation(degrees: Float) {
        game.furniture.setSittingRotation(degrees: degrees)
        game.vehicleWorld.setSittingRotation(degrees: degrees)
    }
}
