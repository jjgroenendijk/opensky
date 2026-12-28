import OpenSkyActorPresentation
import OpenSkyAudio
import OpenSkyCamera
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEffects
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

/// What `CombatImpactEffectsAdapter` reads from the session.
@MainActor
public protocol CombatImpactEffectsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var cinematicCamera: any CinematicCameraPort { get }
    var combat: any CombatPort { get }
    var effects: any EffectsPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var idleWorld: any IdleWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var ragdollWorld: any RagdollWorldPort { get }
    var scripts: any ScriptPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
    var gameSession: (any GameSessionPort)? { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatImpactEffectsAdapter {
    public let game: any CombatImpactEffectsHost
}

extension CombatImpactEffectsAdapter {
    public func showImpact(_ resolved: ResolvedMeleeImpact, at position: SIMD3<Float>) {
        guard
            let impact = resolved.impact,
            showsEffects(of: resolved, at: position)
        else { return }
        let store = game.combatRecords?.footstepStore
        var decal = store?.decal(of: impact)
        let surface: ImpactSurface = if let target = resolved.target {
            .actor(target)
        } else if let normal = resolved.surfaceNormal {
            .surface(normal: normal)
        } else {
            .ground
        }
        decal?.direction = resolved.direction
        decal?.isLeftOut = !resolved.isBlood && !isInReach(resolved, at: position)
        decal?.isForced = resolved.isBlood && resolved.attacker == .player
        game.effects.showImpact(impact, decal: decal, at: position, on: surface)
    }

    /// Blood follows the struck actor, and a projectile's own mark the slow frame rule.
    private func showsEffects(
        of resolved: ResolvedMeleeImpact, at position: SIMD3<Float>
    ) -> Bool {
        if resolved.isBlood, let target = resolved.target {
            return bleeds(target, struckBy: resolved.attacker, at: position)
        }
        return !resolved.isProjectileMark || !slowFrame.skipsEffects(of: resolved.attacker)
    }

    /// Whether the impact's decal and sound play: a projectile's stop in a complex scene, and at
    /// a distance from the camera, which a slow frame shortens.
    func isInReach(_ resolved: ResolvedMeleeImpact, at position: SIMD3<Float>) -> Bool {
        guard resolved.isProjectileMark else { return true }
        return game.gameSession?.isSceneComplex != true && game.effects.showsProjectileMark(
            at: position,
            limitDivisor: slowFrame.markLimitDivisor(firedBy: resolved.attacker)
        )
    }

    /// Whether a complex scene leaves out the blood of a hit at `point`: one in view and far
    /// from the camera.
    private func complexSceneSkipsBlood(
        of target: ReferenceKey, struckBy attacker: ReferenceKey?, at point: SIMD3<Float>?
    ) -> Bool {
        guard
            let session = game.gameSession, session.isSceneComplex, let point,
            ComplexSceneRules.testsDistance(
                attacker: attacker, target: target, fighters: fighterCount
            )
        else { return false }
        return session.viewHolds(point) && !game.effects.showsProjectileMark(
            at: point, limitDivisor: ComplexSceneRules.limitDivisor(seconds: session.frameSeconds)
        )
    }

    private var fighterCount: Int {
        let keys = Set(game.actorWorld.combatActors().map(\.key)).union([.player])
        return keys.count { game.actorWorld.isInCombat($0) }
    }

    var slowFrame: SlowFrameRules {
        SlowFrameRules(seconds: game.gameSession?.frameSeconds ?? 0)
    }

    public func attacks(of actor: ReferenceKey) -> [RaceAttack] {
        game.menuWorld.attacks(of: actor)
    }

    /// The `ATKD` values of the attack `event` starts on `actor`.
    public func attackData(of actor: ReferenceKey, event: String) -> RaceAttack.Properties? {
        ActorAttackList.attack(game.menuWorld.attacks(of: actor), event: event)
    }

    /// The race's `NAM4`, so a blade on flesh finds the blood impact.
    public func impactMaterial(of actor: ReferenceKey) -> FormID? {
        raceDetails(of: actor)?.materialType
    }

    func raceDetails(of actor: ReferenceKey) -> RaceDetails? {
        guard
            let race = game.menuWorld.race(of: actor),
            let races = game.combatRecords?.actorValueBaselines?
                .resolver?.races
        else { return nil }
        return races[race.rawValue]?.details
    }

    /// The actor's RACE `DATA` flags, or nil without a resolved race.
    public func raceFlags(of actor: ReferenceKey) -> Race.Flags? {
        guard
            let race = game.menuWorld.race(of: actor),
            let races = game.combatRecords?.actorValueBaselines?.resolver?.races
        else { return nil }
        return races[race.rawValue]?.flags
    }

    /// A landed hit: screen blood when the player was struck and bleeds, and blood on a melee
    /// attacker's weapon. The weapon's blood has its own rule and does not ask `bleeds`
    /// (docs/skyrim/formats/body-parts.md#blood-around-a-hit).
    public func drewBlood(_ hit: CombatHitRecord, target: ReferenceKey) {
        guard !hit.wasBlocked else { return }
        if target == .player, bleeds(target, struckBy: hit.attacker, at: hit.point) {
            game.effects.splatterScreen(damage: hit.damage)
        }
        guard
            hit.kind == .melee, !hit.isBash, hit.damage > 1, let attacker = hit.attacker,
            !game.effects.hidesGore,
            !frameSkipsBlood(of: target, struckBy: attacker),
            raceFlags(of: target)?.contains(.noWeaponBlood) != true
        else { return }
        game.effects.bloodyWeapon(of: attacker)
    }

    /// The decal always comes. The particle is left out for the Unarmed weapon's set, and the
    /// particle and the sounds on a slow frame. Returns whether the sounds play.
    func showSurfaceStrike(_ strike: SurfaceStrikeImpact, at position: SIMD3<Float>) -> Bool {
        let isSlow = slowFrame.seconds >= SlowFrameRules.slowSeconds
        var decal = game.combatRecords?.footstepStore?.decal(of: strike.impact)
        decal?.isAlone = isSlow || strike.usesUnarmedSet
        if decal != nil || !(isSlow || strike.usesUnarmedSet) {
            game.effects.showImpact(
                strike.impact, decal: decal, at: position, on: .surface(normal: strike.normal)
            )
        }
        return !isSlow
    }

    /// The decal of blood sprayed around a hit, on a world surface.
    public func placeBloodDecal(_ impact: Impact, at position: SIMD3<Float>, normal: SIMD3<Float>) {
        guard let decal = game.combatRecords?.footstepStore?.decal(of: impact) else { return }
        game.effects.placeImpactDecal(decal, at: position, normal: normal)
    }

    /// Whether a hit of `attacker` on `actor` runs the blood step. A race needs both blood flags to
    /// skip it; one alone changes nothing
    /// (docs/skyrim/formats/body-parts.md#blood-around-a-hit).
    public func bleeds(
        _ actor: ReferenceKey, struckBy attacker: ReferenceKey?, at point: SIMD3<Float>?
    ) -> Bool {
        guard
            !frameSkipsBlood(of: actor, struckBy: attacker), !game.effects.hidesGore,
            !complexSceneSkipsBlood(of: actor, struckBy: attacker, at: point),
            !isMarkedBloodless(actor),
            !hasCriticalStage(actor)
        else { return false }
        let race = raceFlags(of: actor) ?? []
        return !race.contains(.child) && !race.contains(.flies)
            && !race.isSuperset(of: [.noBloodSpray, .noBloodDecal])
    }

    private func frameSkipsBlood(
        of actor: ReferenceKey, struckBy attacker: ReferenceKey?
    ) -> Bool {
        var target = SlowFrameRules.Target()
        if actor != .player {
            guard let observed = game.actorWorld.combatActor(key: actor) else { return false }
            // The bound is a sphere around the middle of the capsule.
            let radius = observed.capsule.centreHeight * observed.scale
            target.cameraDistance = game.effects
                .cameraDistance(to: observed.feet + SIMD3(0, 0, radius)).map { $0 - radius }
            target.isDead = observed.isDead
        }
        return slowFrame.skipsBlood(of: target, struckBy: attacker)
    }

    /// `ACBS` flag `0x10000`.
    private func isMarkedBloodless(_ actor: ReferenceKey) -> Bool {
        game.menuWorld.recordFlags(of: actor)?.contains(.doesNotBleed) == true
    }

    /// The body turns, or has turned, to goo or ash.
    private func hasCriticalStage(_ actor: ReferenceKey) -> Bool {
        let state = game.scripts.bridge?.scriptedState(of: actor)
        return (state?.value(ScriptedStateName.criticalStage) ?? 0) != 0
    }

    public func actorFlies(_ actor: ReferenceKey) -> Bool {
        raceFlags(of: actor)?.contains(.flies) ?? false
    }

    public func actorIsChild(_ actor: ReferenceKey) -> Bool {
        raceFlags(of: actor)?.contains(.child) ?? false
    }

    public func canBeKilled(_ target: ReferenceKey, by attacker: ReferenceKey) -> Bool {
        game.ragdollWorld.zeroHealthOutcome(of: target, killer: attacker) == .dies
    }

    public func startKillMove(_ attempt: KillMoveAttempt) -> Bool {
        guard game.idleWorld.idles.startKillMove(
            attempt.action, attacker: attempt.attacker, target: attempt.target,
            kills: attempt.kills
        ) else { return false }
        if attempt.attacker == .player {
            game.cinematicCamera.playKillCam(
                attacker: .player, target: attempt.target, remainingHostiles: 0, force: true
            )
        }
        // The player as victim watches from behind (docs/skyrim/animation/paired-animations.md).
        if
            attempt.target == .player, let session = game.gameSession,
            session.movementMode == .walk
        {
            session.setMovementMode(.thirdPerson)
        }
        return true
    }

    /// The release check passed: the kill cam follows the shot.
    public func playRangedKillCam(projectile: Int, target: ReferenceKey) {
        game.cinematicCamera.playRangedKillCam(projectile: projectile, target: target)
    }

    public func isInKillMove(_ key: ReferenceKey) -> Bool {
        game.idleWorld.idles.pairedAnimation(of: key)?.isKillMove == true
    }

    public func usesFurniture(_ key: ReferenceKey) -> Bool {
        let state = game.idleWorld.idles.furnitureResolution.uses[key]?.sitState
        return state != nil && state != .notSitting
    }
}
