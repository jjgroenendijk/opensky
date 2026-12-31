public import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyPerception
public import OpenSkyPerceptionInterface
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
public import OpenSkyWorldInterface
import simd

/// Answers the furniture, package, and perception worlds by forwarding to the narrow
/// parts, so the coordinators reach only the part they need.
public final class AIWorlds {
    let seating: AISeatingAdapter
    let perceptionSense: AIPerceptionSenseAdapter
    let navigation: AINavigationAdapter
    let packageMoves: AIPackageMovesAdapter
    let packageState: AIPackageStateAdapter
    let packageFood: AIPackageFoodAdapter
    let packageActs: AIPackageActsAdapter
    let situations: AIPackageSituationsAdapter
    let guards: AIGuardAdapter
    let flights: AIFlightAdapter
    let offscreenHomes = OffscreenHomeCache()

    var horses: AIHorsesAdapter {
        AIHorsesAdapter(navigation: navigation, moves: packageMoves, state: packageState)
    }

    init(_ adapter: AIWorldAdapter) {
        seating = adapter.seating
        perceptionSense = adapter.perceptionSense
        navigation = adapter.navigation
        packageMoves = adapter.packageMoves
        packageState = adapter.packageState
        packageFood = adapter.packageFood
        packageActs = adapter.packageActs
        situations = adapter.frames.situations
        guards = adapter.guards
        flights = adapter.frames.flights
    }

    public func packageSeat(
        in furniture: ReferenceKey, actor: ReferenceKey, animation: UInt16
    ) -> PackageSeat? {
        seating.packageSeat(in: furniture, actor: actor, animation: animation)
    }

    public func packageSandboxOffers(
        for actor: ReferenceKey, in request: SandboxSeatRequest
    ) -> [SandboxOffer] {
        seating.packageSandboxOffers(for: actor, in: request)
    }

    public func packageSandboxSeat(
        for actor: ReferenceKey, in furniture: ReferenceKey, index: Int
    ) -> PackageSeat? {
        seating.packageSandboxSeat(for: actor, in: furniture, index: index)
    }

    public func packageSeatEntry(
        _ actor: ReferenceKey, into seat: PackageSeat
    ) -> FurnitureEntryChoice {
        seating.packageSeatEntry(actor, into: seat)
    }

    public func seatPackageActor(
        _ actor: ReferenceKey, in seat: PackageSeat, instantly: Bool
    ) {
        seating.seatPackageActor(actor, in: seat, instantly: instantly)
    }

    public func turnPackageActor(
        _ actor: ReferenceKey, toHeading heading: Float, within tolerance: Float
    ) -> Float? {
        seating.turnPackageActor(actor, toHeading: heading, within: tolerance)
    }

    public func unseatPackageActor(_ actor: ReferenceKey, from seat: PackageSeat?) {
        seating.unseatPackageActor(actor, from: seat)
    }

    public func packagePlaceLeft(
        _ place: SandboxHeldPlace, by actor: ReferenceKey
    ) -> SandboxPlaceHold {
        seating.packagePlaceLeft(place, by: actor)
    }

    public func packageActorSeat(_ actor: ReferenceKey) -> PackageSeat? {
        seating.actorSeat(actor)
    }

    public func furnitureSeats(of furniture: ReferenceKey) -> [FurnitureSeat]? {
        seating.furnitureSeats(of: furniture)
    }

    public func furnitureActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>? {
        seating.furnitureActorPosition(actor)
    }

    public func furnitureActorHasKeyword(_ actor: ReferenceKey, _ keyword: FormID) -> Bool {
        seating.furnitureActorHasKeyword(actor, keyword)
    }

    public func isFurnitureInUse(
        _ furniture: ReferenceKey,
        marker: Int?,
        ignoringReserved: Bool
    ) -> Bool {
        seating.isFurnitureInUse(furniture, marker: marker, ignoringReserved: ignoringReserved)
    }

    public func isPlayerUsing(_ furniture: ReferenceKey) -> Bool {
        seating.isPlayerUsing(furniture)
    }

    public func setSittingRotation(degrees: Float) {
        seating.setSittingRotation(degrees: degrees)
    }

    public func bodyPoints(of actor: ReferenceKey) -> ActorBodyPoints? {
        perceptionSense.points(of: actor)
    }

    public func hasClearLine(
        from observer: ReferenceKey, toBodyOf target: ReferenceKey
    ) -> Bool {
        guard let eye = bodyPoints(of: observer)?.eye, let body = bodyPoints(of: target) else {
            return false
        }
        return [body.eye, body.upper, body.middle, body.lower].contains {
            perceptionHasLineOfSight(from: eye, to: $0)
        }
    }

    public func combatAimPoint(
        at target: ReferenceKey, by shooter: ReferenceKey, aimsLow: Bool
    ) -> SIMD3<Float>? {
        perceptionSense.combatAimPoint(at: target, by: shooter, aimsLow: aimsLow)
    }

    public func combatAimDrifts(
        at target: ReferenceKey, by shooter: ReferenceKey
    ) -> [SIMD3<Float>] {
        perceptionSense.combatAimDrifts(at: target, by: shooter)
    }

    public func combatIsDark(for actor: ReferenceKey) -> Bool {
        perceptionSense.combatIsDark(for: actor)
    }

    public func shoutAimPoint(of target: ReferenceKey) -> SIMD3<Float>? {
        packageActs.references.shoutAimPoint(of: target)
    }

    public func scriptLightLevel(of actor: ReferenceKey) -> Float {
        perceptionSense.scriptLightLevel(of: actor)
    }

    public func perceptionHasLineOfSight(
        from origin: SIMD3<Float>,
        to destination: SIMD3<Float>
    ) -> Bool {
        perceptionSense.perceptionHasLineOfSight(from: origin, to: destination)
    }

    public func mountPackageActor(
        _ rider: ReferenceKey, claimed: Set<ReferenceKey>
    ) -> ReferenceKey? {
        horses.mountPackageActor(rider, claimed: claimed)
    }

    public func seatPackageActor(_ rider: ReferenceKey, onSaved mount: ReferenceKey) -> Bool {
        horses.seatPackageActor(rider, onSaved: mount)
    }

    public func packageMountPlace(
        for rider: ReferenceKey, claimed: Set<ReferenceKey>
    ) -> PackageMountPlace? {
        horses.packageMountPlace(for: rider, claimed: claimed)
    }

    public func boardPackageActor(_ rider: ReferenceKey, at place: PackageMountPlace) {
        navigation.game.vehicleWorld.getOn(
            rider, mount: place.mount, bone: AINavigationAdapter.saddleBone, from: place.point
        )
    }

    public func dismountPackageActor(_ rider: ReferenceKey, atOnce: Bool) {
        navigation.dismountPackageActor(rider, atOnce: atOnce)
    }

    public func packageRide(of rider: ReferenceKey) -> PackageRide {
        navigation.packageRide(of: rider)
    }

    public var camera: AICameraPose? {
        navigation.camera
    }

    public func actorCandidates() -> [AIActorCandidate] {
        navigation.actorCandidates()
    }

    public func nearestCollisionHit(ray: InteractionRay) -> InteractionRayHit? {
        navigation.nearestCollisionHit(ray: ray)
    }

    public func residentActor(for reference: FormID) -> ReferenceKey? {
        navigation.residentActor(for: reference)
    }

    public func moveActor(
        _ actor: ReferenceKey,
        to point: SIMD3<Float>
    ) -> NPCMoveCommandResult {
        AIPackageSteps(owner: self).moveActor(actor, to: point)
    }

    public func stopActor(_ actor: ReferenceKey) -> Bool {
        navigation.stopActor(actor)
    }

    public func isHostile(_ actor: ReferenceKey) -> Bool {
        navigation.isHostile(actor)
    }

    public func setHostile(_ hostile: Bool, actor: ReferenceKey) {
        navigation.setHostile(hostile, actor: actor)
    }

    public var animationClips: ActorClipLoader? {
        navigation.animationClips
    }
}

extension AIWorlds: PapyrusFurnitureBridge {}
extension AIWorlds: PackageWorld {}
extension AIWorlds: OffscreenScheduleWorld {}
extension AIWorlds: AINavigationWorld {}
extension AIWorlds: NPCAnimationWorld {}
extension AIWorlds: AIWorldPort {}
