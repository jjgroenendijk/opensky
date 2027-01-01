// What a dragon flight test's session answers, and what the flight did to it.

import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

@MainActor
final class FakeDragonFlightWorld: DragonFlightWorld {
    let dragonFlightSettings = DragonFlightSettings.standard
    var candidates: [DragonFlightCandidate] = []
    var held: [ReferenceKey] = []
    var released: [ReferenceKey] = []
    var grab = FakeGrab()
    var raised: [String] = []
    var dust: [SIMD3<Float>] = []
    var lastMove: DragonFlightState?
    var perches: [DragonPerch] = []
    /// What the landing idle tree answers for a perch, keyed by nil for no perch.
    var treeEvents: [ReferenceKey?: String] = [:]

    func dragonFlightCandidates() -> [DragonFlightCandidate] {
        candidates
    }

    func dragonPerches() -> [DragonPerch] {
        perches
    }

    var landingMarkers: [DragonLandingMarker] = []

    func dragonLandingMarkers() -> [DragonLandingMarker] {
        landingMarkers
    }

    /// How the landing clip moves the root: z up.
    var clipTravel = SIMD3<Float>.zero

    /// Every passing landing idle for a perch, when one clip is not enough.
    var treeClips: [ReferenceKey?: [DragonLandingClip]] = [:]

    func landingClips(for _: ReferenceKey, perch: ReferenceKey?) -> [DragonLandingClip] {
        treeClips[perch]
            ?? treeEvents[perch]
            .map { [DragonLandingClip(event: $0, travel: clipTravel, seconds: 2)] }
            ?? []
    }

    /// What each take-off action's idle tree answers.
    var takeOffTrees: [String: [DragonLandingClip]] = [:]

    func takeOffClips(for _: ReferenceKey, action: String) -> [DragonLandingClip] {
        takeOffTrees[action] ?? []
    }

    /// The stored maximum height everywhere, or nil for none.
    var maxHeight: Float?

    func flightMaxHeight(at _: SIMD2<Float>) -> Float? {
        maxHeight
    }

    var reachedPackageTargets: [ReferenceKey] = []

    func flightReachedPackageTarget(_ actor: ReferenceKey) {
        reachedPackageTargets.append(actor)
    }

    func holdForFlight(_ actor: ReferenceKey) -> (feet: SIMD3<Float>, yaw: Float)? {
        held.append(actor)
        return candidates.first { $0.key == actor }.map { ($0.feet, $0.yaw) }
    }

    func moveFlying(
        _: ReferenceKey, state: DragonFlightState,
        inputs _: [(name: String, value: BehaviorVariableValue)]
    ) {
        lastMove = state
    }

    func releaseFromFlight(_ actor: ReferenceKey) {
        released.append(actor)
    }

    /// The graph's root travel each step; nil stands for a dragon with no graph.
    var rootTravel: GraphRootTravel?
    private(set) var collectingTravel: Bool?

    func flightRootTravel(of _: ReferenceKey, collecting: Bool) -> GraphRootTravel? {
        collectingTravel = collecting
        return rootTravel
    }

    func flightGroundHeight(at _: SIMD2<Float>) -> Float? {
        0
    }

    var heldKills: [ReferenceKey] = []

    func killHeldDragon(_ actor: ReferenceKey) {
        heldKills.append(actor)
    }

    func raiseFlightEvent(_ name: String, on _: ReferenceKey) {
        raised.append(name)
    }

    func playLandingDust(_: ReferenceKey, at point: SIMD3<Float>) {
        dust.append(point)
    }

    /// Whether the activate tree finds an idle for the instant entry.
    var entersInstantly = true
    var instantEntries: [ReferenceKey] = []
    var leftPerches: [ReferenceKey] = []

    func enterPerchInstantly(_: ReferenceKey, on perch: DragonPerch) -> Bool {
        instantEntries.append(perch.reference)
        return entersInstantly
    }

    func leavePerch(_ actor: ReferenceKey) {
        leftPerches.append(actor)
    }

    var recordedPerches: [ReferenceKey?] = []

    func recordPerch(_: ReferenceKey, on perch: DragonPerch?) {
        recordedPerches.append(perch?.reference)
    }

    /// The dragon's graph still loads.
    var graphIsStarting = false

    func flightGraphIsStarting(_: ReferenceKey) -> Bool {
        graphIsStarting
    }
}

// MARK: - Grabs

extension FakeDragonFlightWorld {
    func grabTarget(_: ReferenceKey) -> DragonGrabTarget? {
        grab.target
    }

    func grabClips(for _: ReferenceKey, target _: ReferenceKey) -> DragonGrabClips? {
        grab.clips
    }

    func flightIdlePasses(
        _ idle: ResolvedFormID, for _: ReferenceKey, target _: ReferenceKey
    ) -> Bool {
        !grab.failingIdles.contains(idle)
    }

    func grabClipIsTweening(_: ReferenceKey) -> Bool {
        grab.isTweening
    }

    func seizeGrabTarget(_ target: ReferenceKey, by _: ReferenceKey) {
        grab.log.append("seize \(target)")
    }

    func carryGrabTarget(_: ReferenceKey, by _: ReferenceKey, node: String) {
        grab.carries += 1
        grab.node = node
    }

    func releaseGrabTarget(_ target: ReferenceKey, by _: ReferenceKey, node _: String) {
        grab.log.append("release \(target)")
    }
}

/// What a grab test's session answers, and what the grab did.
struct FakeGrab {
    var target: DragonGrabTarget?
    var clips: DragonGrabClips?
    var failingIdles: Set<ResolvedFormID> = []
    var isTweening = false
    var log: [String] = []
    var carries = 0
    var node: String?
}
