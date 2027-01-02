// A trap world that records what the trap natives asked of it.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkyWorldState

final class FakeTrapWorld: PapyrusTrapWorldBridge {
    struct Placed {
        let base: ReferenceKey
        let anchor: ReferenceKey
        let count: Int
    }

    struct Push {
        let source: ReferenceKey
        let direction: SIMD3<Float>?
        let speed: Float
    }

    struct Shot {
        let weapon: ReferenceKey
        let source: ReferenceKey
        let ammunition: ReferenceKey?
    }

    var placed: [Placed] = []
    var impulses: [(impulse: SIMD3<Float>, reference: ReferenceKey)] = []
    var pushes: [Push] = []
    var staggers: [(actor: ReferenceKey, magnitude: Float)] = []
    var incomingStaggerScale: [ReferenceKey: Float] = [:]
    struct Knockdown {
        let source: ReferenceKey
        let magnitude: Float
    }

    var knockdowns: [Knockdown] = []
    var motionTypes: [ReferenceKey: ReferenceMotionType] = [:]
    var resets: [(reference: ReferenceKey, target: ReferenceKey?)] = []
    var shots: [Shot] = []
    /// False refuses every `Reset`.
    var resetsReferences = true

    func placeAtMe(_ base: ReferenceKey, at anchor: ReferenceKey, count: Int) -> ReferenceKey? {
        placed.append(Placed(base: base, anchor: anchor, count: count))
        return .generated(42)
    }

    func attachAshPile(_ base: ReferenceKey, to actor: ReferenceKey) -> ReferenceKey? {
        placeAtMe(base, at: actor, count: 1)
    }

    func applyImpulse(_ impulse: SIMD3<Float>, to reference: ReferenceKey) -> Bool {
        impulses.append((impulse, reference))
        return true
    }

    func pushActor(
        _: ReferenceKey, awayFrom source: ReferenceKey,
        along direction: SIMD3<Float>?, speed: Float
    ) -> Bool {
        pushes.append(Push(source: source, direction: direction, speed: speed))
        return true
    }

    func knockDownActor(
        _: ReferenceKey, awayFrom source: ReferenceKey, magnitude: Float
    ) -> Bool {
        knockdowns.append(Knockdown(source: source, magnitude: magnitude))
        return true
    }

    struct TrapHit {
        let victim: ReferenceKey
        let cause: ReferenceKey
        let damage: Float
    }

    var trapHits: [TrapHit] = []
    func noteTrapHit(on victim: ReferenceKey, by cause: ReferenceKey, damage: Float) {
        trapHits.append(TrapHit(victim: victim, cause: cause, damage: damage))
    }

    var struckWithoutKiller: [ReferenceKey] = []
    func noteStrikeWithoutKiller(on victim: ReferenceKey) {
        struckWithoutKiller.append(victim)
    }

    var detectionEvents: [(owner: ReferenceKey, level: Float)] = []
    func createDetectionEvent(owner: ReferenceKey, level: Float, at _: SIMD3<Float>) {
        detectionEvents.append((owner, level))
    }

    func staggerActor(_ actor: ReferenceKey, magnitude: Float) -> Bool {
        staggers.append((actor, magnitude))
        return true
    }

    /// The actors below the High process level.
    var lowDetailActors: Set<ReferenceKey> = []
    var refusingActors: Set<ReferenceKey> = []
    func isAtFullAIDetail(_ actor: ReferenceKey) -> Bool {
        !lowDetailActors.contains(actor)
    }

    func refusesAreaStagger(_ actor: ReferenceKey) -> Bool {
        refusingActors.contains(actor)
    }

    func incomingStagger(_ strength: Float, on actor: ReferenceKey) -> Float {
        strength * (incomingStaggerScale[actor] ?? 1)
    }

    func setMotionType(_ motionType: ReferenceMotionType, of reference: ReferenceKey) -> Bool {
        motionTypes[reference] = motionType
        return true
    }

    private(set) var contentResets: [ReferenceKey] = []

    func resetContents(of entry: RuntimeReferenceEntry) {
        contentResets.append(entry.key)
    }

    func resetReference(_ reference: ReferenceKey, to target: ReferenceKey?) -> Bool {
        guard resetsReferences else { return false }
        resets.append((reference, target))
        return true
    }

    func fireWeapon(
        _ weapon: ReferenceKey, from source: ReferenceKey, ammunition: ReferenceKey?
    ) -> Bool {
        shots.append(Shot(weapon: weapon, source: source, ammunition: ammunition))
        return true
    }
}
