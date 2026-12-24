// The life of an explosion: it starts when its model has loaded, hits at the `Hit` key of
// the model, pushes loose bodies one update later, and ends after its life. See
// docs/skyrim/combat/explosions.md#the-life-of-an-explosion.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

/// One explosion between its creation and its end.
struct LiveExplosion {
    /// The serial of its report.
    let serial: Int
    let spec: ExplosionSpec
    let model: String
    let position: SIMD3<Float>
    let cause: ExplosionCause
    let origin: ExplosionOrigin
    /// Nil until the model has loaded.
    var timing: ExplosionModelTiming?
    var age: Float = 0
    var hasHit = false
    var pushesNext = false
}

extension ExplosionRuntime {
    /// Runs every live explosion once, then lets `seconds` pass for it.
    func advanceLive(_ seconds: Float) {
        guard seconds.isFinite, seconds > 0, !live.isEmpty else { return }
        let running = live
        live = []
        let kept = running.compactMap { explosion -> LiveExplosion? in
            guard var next = update(explosion) else { return nil }
            guard let timing = next.timing else { return next }
            next.age += seconds
            return next.age > timing.lifeSeconds ? nil : next
        }
        // A blast that a hit set off joined `live` meanwhile.
        live = kept + live
    }

    /// One update. Nil when the model cannot load, so the explosion never starts.
    func update(_ explosion: LiveExplosion) -> LiveExplosion? {
        var explosion = explosion
        if explosion.pushesNext {
            explosion.pushesNext = false
            push(explosion.spec, at: explosion.position, source: explosion.origin.struck)
        }
        if explosion.timing == nil {
            switch world?.explosionModelState(explosion.model) {
            case let .loaded(timing):
                explosion.timing = timing
                start(explosion, timing: timing)
            case .loading: return explosion
            case .failed, nil: return nil
            }
        }
        if !explosion.hasHit, let timing = explosion.timing, explosion.age >= timing.hitSeconds {
            explosion.hasHit = true
            explosion.pushesNext = true
            hit(explosion)
        }
        return explosion
    }

    /// The sounds, the looks, the splash, and the noise.
    private func start(_ explosion: LiveExplosion, timing: ExplosionModelTiming) {
        let (spec, position) = (explosion.spec, explosion.position)
        for sound in spec.sounds {
            world?.playExplosionSound(sound, at: position)
        }
        // A projectile's blast is its shooter's event already; a spell's or a script's
        // blast is one only when it has an owner (docs/skyrim/ai/detection-events.md).
        let origin = explosion.origin
        if explosion.cause != .projectile, let owner = origin.cause ?? origin.shooter {
            world?.noteExplosionSound(owner: owner, level: spec.soundLevel, at: position)
        }
        world?.showExplosionModel(explosion.model, at: position, seconds: timing.lifeSeconds)
        if let light = spec.light {
            world?.showExplosionLight(light, at: position, seconds: timing.lightSeconds)
        }
        splash(spec, at: position)
        let swapped = startImageSpaceSwap(spec, at: position)
        changeReport(explosion.serial) {
            $0.soundsPlayed = spec.sounds.count
            $0.swapApplied = swapped
        }
    }

    private func hit(_ explosion: LiveExplosion) {
        let (spec, position) = (explosion.spec, explosion.position)
        var origin = explosion.origin
        if let reference = origin.reference {
            origin.cause = world?.causeSet(on: reference)
        }
        if let dataSet = spec.impactDataSet {
            world?.playExplosionImpact(dataSet, at: position)
        }
        let strength = startImageSpace(spec, at: position)
        let (reached, shielded) = reach(spec, at: position, origin: origin)
        let damaged = damage(spec, reached: reached, at: position, origin: origin)
        var enchanted: [ReferenceKey] = []
        if let enchantment = spec.enchantment, !reached.isEmpty {
            enchanted = world?.castExplosionEnchantment(
                enchantment, from: origin.shooter, on: reached.map(\.key)
            ) ?? []
        }
        knockDown(spec, at: position, origin: origin)
        let broken = damageObjects(spec, at: position, origin: origin)
        changeReport(explosion.serial) {
            $0.imageSpaceStrength = strength
            $0.shielded = shielded
            $0.damaged = damaged
            $0.enchanted = enchanted
            $0.objectsDamaged = broken
        }
    }

    private func changeReport(_ serial: Int, _ change: (inout ExplosionReport) -> Void) {
        guard let index = reports.lastIndex(where: { $0.serial == serial }) else { return }
        change(&reports[index])
    }
}
