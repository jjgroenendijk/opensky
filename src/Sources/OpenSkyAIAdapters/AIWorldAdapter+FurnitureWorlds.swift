public import OpenSkyAIPackages
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyPerception
public import OpenSkyPerceptionInterface
public import OpenSkyPlayer
public import OpenSkyWorldInterface
import simd

extension AIWorldAdapter {
    /// Answers the furniture coordinator and the player's stand request from the seating part.
    public final class FurnitureWorlds {
        let seating: AISeatingAdapter

        init(_ adapter: AIWorldAdapter) {
            seating = adapter.seating
        }

        public func furnitureSeats(of furniture: ReferenceKey) -> [FurnitureSeat]? {
            seating.furnitureSeats(of: furniture)
        }

        public func furnitureActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>? {
            seating.furnitureActorPosition(actor)
        }

        public func furnitureActorPose(_ actor: ReferenceKey) -> FurniturePose? {
            seating.furnitureActorPose(actor)
        }

        public func furnitureEntry(
            into seat: PackageSeat, for actor: ReferenceKey
        ) -> FurnitureEntryChoice {
            seating.furnitureEntry(into: seat, for: actor)
        }

        public func furnitureIsSpecial(_ furniture: ReferenceKey) -> Bool {
            seating.furnitureIsSpecial(furniture)
        }

        public func furnitureOwnerAllows(_ actor: ReferenceKey, _ furniture: ReferenceKey) -> Bool {
            seating.furnitureOwnerAllows(actor, furniture)
        }

        public func furnitureActorTraits(_ actor: ReferenceKey) -> FurnitureActorTraits {
            seating.furnitureActorTraits(actor)
        }

        public func furnitureActorHasKeyword(_ actor: ReferenceKey, _ keyword: FormID) -> Bool {
            seating.furnitureActorHasKeyword(actor, keyword)
        }

        public func placeSeated(_ actor: ReferenceKey, in occupancy: FurnitureOccupancy) {
            seating.placeSeated(actor, in: occupancy)
        }

        public func placeStanding(
            _ actor: ReferenceKey, from occupancy: FurnitureOccupancy, exit: FurnitureExit?
        ) {
            seating.placeStanding(actor, from: occupancy, exit: exit)
        }

        public func repeatExit(of actor: ReferenceKey) {
            seating.poses.repeatExit(of: actor)
        }

        public func furnitureExitIsLoading(_ actor: ReferenceKey) -> Bool {
            seating.furnitureExitIsLoading(actor)
        }

        public func furnitureMotion(of actor: ReferenceKey) -> FurnitureMotionSample? {
            seating.furnitureMotion(of: actor)
        }

        public func furnitureChange(of actor: ReferenceKey) -> FurnitureUse.SitState? {
            seating.poses.furnitureChange(of: actor)
        }

        public func takeOffFurniture(_ actor: ReferenceKey) {
            seating.poses.leaveAtOnce(actor)
        }

        public func furnitureInstantExit(of actor: ReferenceKey) -> ClipTrack? {
            seating.poses.furnitureInstantExit(of: actor)
        }

        public func moveFurnitureActor(_ actor: ReferenceKey, to pose: FurniturePose) {
            seating.moveFurnitureActor(actor, to: pose)
        }

        public func finishStanding(_ actor: ReferenceKey, at pose: FurniturePose) {
            seating.finishStanding(actor, at: pose)
        }

        public func residentFurniture() -> [ReferenceKey] {
            seating.residentFurniture()
        }

        public func turnSeatedPlayerView(toYaw yaw: Float) {
            seating.turnSeatedPlayerView(toYaw: yaw)
        }

        public func playerAskedToStand() {
            seating.playerAskedToStand()
        }
    }

    /// Answers the perception pass from the perception sense part.
    public final class PerceptionWorlds {
        let perceptionSense: AIPerceptionSenseAdapter
        private let offscreen: AIOffscreenScheduleAdapter

        init(_ adapter: AIWorldAdapter) {
            perceptionSense = adapter.perceptionSense
            offscreen = adapter.worlds.offscreen
        }

        public func perceptionHasLineOfSight(
            from origin: SIMD3<Float>,
            to destination: SIMD3<Float>
        ) -> Bool {
            perceptionSense.perceptionHasLineOfSight(from: origin, to: destination)
        }

        public func perceptionCandidates() -> [PerceptionCandidate] {
            perceptionSense.perceptionCandidates()
        }

        public func perceptionCandidates(
            isDue: (ReferenceKey, SIMD3<Float>) -> Bool
        ) -> (present: [ReferenceKey], fresh: [PerceptionCandidate]) {
            perceptionSense.perceptionCandidates(isDue: isDue)
        }

        public func perceptionTargets() -> [PerceptionTarget] {
            perceptionSense.perceptionTargets()
        }

        public func perceptionActorPairs() -> [DetectionPairKey] {
            perceptionSense.perceptionActorPairs()
        }

        public func perceptionGroups() -> [PerceptionGroup] {
            perceptionSense.perceptionGroups()
        }

        public func perceptionDistantPairs() -> [PerceptionDistantPair] {
            perceptionSense.distantPairs(storedPlace: offscreen.storedPlace(of:))
        }

        public func perceptionPlayer() -> PerceptionObserver? {
            perceptionSense.perceptionPlayer()
        }
    }
}

extension AIWorldAdapter.FurnitureWorlds: FurnitureWorld {}
extension AIWorldAdapter.FurnitureWorlds: PlayerFurnitureDriving {}
extension AIWorldAdapter.PerceptionWorlds: PerceptionSessionWorld {}
