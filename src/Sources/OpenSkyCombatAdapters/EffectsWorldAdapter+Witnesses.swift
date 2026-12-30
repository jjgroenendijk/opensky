import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAudio
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyEffects
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyMenusInterface
public import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
public import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

extension EffectsWorldAdapter: ImpulseWorld {}
extension EffectsWorldAdapter: PapyrusTrapWorldBridge {}
extension EffectsWorldAdapter: PapyrusEffectPresenting {}

/// Witnesses that forward to the narrow parts of `EffectsWorldAdapter`.
extension EffectsWorldAdapter {
    public func impulseBodies() -> [ImpulseBody] {
        bodyImpulses.impulseBodies()
    }

    public func playCollision(_ collision: BodyCollision) {
        bodyImpulses.playCollision(collision)
    }

    public func applyBodyImpulse(_ impulse: BodyImpulse) {
        bodyImpulses.applyBodyImpulse(impulse)
    }

    public func impulseActors() -> [MeleeTarget] {
        bodyImpulses.impulseActors()
    }

    public func waterContacts(_ contacts: [WaterSample]) {
        bodyImpulses.waterContacts(contacts)
    }

    public func waterHeight(at position: SIMD2<Float>) -> Float? {
        bodyImpulses.waterHeight(at: position)
    }

    public func waterCurrent(at point: SIMD3<Float>) -> SIMD3<Float>? {
        bodyImpulses.waterCurrent(at: point)
    }

    public func isDangerousWater(at point: SIMD3<Float>) -> Bool {
        bodyImpulses.isDangerousWater(at: point)
    }

    public func raceSize(of actor: ReferenceKey) -> Int {
        bodyImpulses.raceSize(of: actor)
    }

    public func waterPushRace(of actor: ReferenceKey) -> WaterPushRace {
        bodyImpulses.waterPushRace(of: actor)
    }

    public func isPushable(_ actor: ReferenceKey) -> Bool {
        bodyImpulses.isPushable(actor)
    }

    public func race(of actor: ReferenceKey) -> Race? {
        bodyImpulses.races.race(of: actor)
    }

    public func actorHealth(of actor: ReferenceKey) -> (current: Float, maximum: Float)? {
        bodyImpulses.actorHealth(of: actor)
    }

    public func knockDown(
        _ actor: ReferenceKey,
        from source: SIMD3<Float>,
        magnitude: Float
    ) -> Bool {
        knockDown(actor, from: source, magnitude: magnitude, staggerMult: 1)
    }

    public func knockDown(
        _ actor: ReferenceKey, from source: SIMD3<Float>, magnitude: Float, staggerMult: Float
    ) -> Bool {
        guard !trapControl.isRestrained(actor) else { return false }
        return bodyImpulses.knockDown(
            actor, from: source, magnitude: magnitude, staggerMult: staggerMult
        )
    }

    public func knockActor(_ actor: ReferenceKey, velocity: SIMD3<Float>, knockdown: Bool) -> Bool {
        bodyImpulses.knockActor(actor, velocity: velocity, knockdown: knockdown)
    }

    public func applyPhysicsDamage(_ amount: Float, to actor: ReferenceKey) -> Bool {
        bodyImpulses.applyPhysicsDamage(amount, to: actor)
    }

    public func showSplash(_ splash: SplashEvent) {
        bodyImpulses.showSplash(splash)
    }

    public func showWaterRipple(at position: SIMD3<Float>, strength: Float) {
        bodyImpulses.showWaterRipple(at: position, strength: strength)
    }

    public func actorSplashBody(of actor: ReferenceKey) -> ActorSplashBody? {
        bodyImpulses.actorSplashBody(of: actor)
    }

    public func showActorSplash(_ splash: ActorSplash) {
        bodyImpulses.showActorSplash(splash)
    }

    public func setMotionType(
        _ motionType: ReferenceMotionType,
        of reference: ReferenceKey
    ) -> Bool {
        trapControl.setMotionType(motionType, of: reference)
    }

    public func resetReference(_ reference: ReferenceKey, to target: ReferenceKey?) -> Bool {
        trapControl.resetReference(reference, to: target)
    }

    public func fireWeapon(
        _ weapon: ReferenceKey, from source: ReferenceKey, ammunition: ReferenceKey?
    ) -> Bool {
        trapControl.fireWeapon(weapon, from: source, ammunition: ammunition)
    }

    public func placeAtMe(
        _ base: ReferenceKey,
        at anchor: ReferenceKey,
        count: Int
    ) -> ReferenceKey? {
        trapControl.placeAtMe(base, at: anchor, count: count)
    }

    public func attachAshPile(
        _ base: ReferenceKey, to actor: ReferenceKey
    ) -> ReferenceKey? {
        trapControl.attachAshPile(base, to: actor)
    }

    @discardableResult
    public func placeLaunchedHazard(
        _ hazard: ReferenceKey, at position: SIMD3<Float>, launch: HazardLaunch
    ) -> Bool {
        trapControl.placeLaunchedHazard(hazard, at: position, launch: launch)
    }

    @discardableResult
    public func spawnLaunchedHazard(
        _ hazard: ReferenceKey, on anchor: ReferenceKey, launch: HazardLaunch
    ) -> Bool {
        trapControl.spawnLaunchedHazard(hazard, on: anchor, launch: launch)
    }

    public func applyImpulse(_ impulse: SIMD3<Float>, to reference: ReferenceKey) -> Bool {
        trapControl.applyImpulse(impulse, to: reference)
    }

    public func pushActor(
        _ actor: ReferenceKey, awayFrom source: ReferenceKey,
        along direction: SIMD3<Float>?, speed: Float
    ) -> Bool {
        trapControl.pushActor(actor, awayFrom: source, along: direction, speed: speed)
    }

    public func knockDownActor(
        _ actor: ReferenceKey, awayFrom source: ReferenceKey, magnitude: Float
    ) -> Bool {
        trapControl.knockDownActor(actor, awayFrom: source, magnitude: magnitude)
    }

    public func staggerActor(_ actor: ReferenceKey, magnitude: Float) -> Bool {
        trapControl.staggerActor(actor, magnitude: magnitude)
    }

    public func isAtFullAIDetail(_ actor: ReferenceKey) -> Bool {
        trapControl.isAtFullAIDetail(actor)
    }

    public func refusesAreaStagger(_ actor: ReferenceKey) -> Bool {
        trapControl.refusesAreaStagger(actor)
    }

    public func incomingStagger(_ strength: Float, on actor: ReferenceKey) -> Float {
        trapControl.incomingStagger(strength, on: actor)
    }

    public func objectCause(of maker: ReferenceKey) -> ReferenceKey? {
        blasts.objectCause(of: maker)
    }

    public func noteTrapHit(on victim: ReferenceKey, by cause: ReferenceKey, damage: Float) {
        trapBlame.noteTrapHit(on: victim, by: cause, damage: damage)
    }

    public func noteAttack(on victim: ReferenceKey, by cause: ReferenceKey) {
        trapBlame.noteAttack(on: victim, by: cause)
    }

    public func isRestrained(_ actor: ReferenceKey) -> Bool {
        trapControl.isRestrained(actor)
    }

    public func noteStrikeWithoutKiller(on victim: ReferenceKey) {
        trapBlame.game.crime.noteStrikeWithoutKiller(on: victim)
    }

    public func createDetectionEvent(
        owner: ReferenceKey, level: Float, at position: SIMD3<Float>
    ) {
        trapControl.createDetectionEvent(owner: owner, level: level, at: position)
    }

    public func playEffect(
        _ effect: ReferenceKey, on target: ReferenceKey, duration: Float?, facing: ReferenceKey?
    ) -> Bool {
        trapControl.playEffect(effect, on: target, duration: duration, facing: facing)
    }

    public func stopEffect(_ effect: ReferenceKey, on target: ReferenceKey) -> Bool {
        trapControl.stopEffect(effect, on: target)
    }

    public func applyImageSpaceModifier(
        _ modifier: ReferenceKey, strength: Float, held: Bool, fadeSeconds: Float
    ) -> Bool {
        trapControl.applyImageSpaceModifier(
            modifier,
            strength: strength,
            held: held,
            fadeSeconds: fadeSeconds
        )
    }

    public func removeImageSpaceModifier(_ modifier: ReferenceKey, fadeSeconds: Float) {
        trapControl.removeImageSpaceModifier(modifier, fadeSeconds: fadeSeconds)
    }

    public func explosionTargets() -> [MeleeTarget] {
        blasts.explosionTargets()
    }

    public func explosionViewer() -> SIMD3<Float>? {
        blasts.explosionViewer()
    }

    public var isKillCamPlaying: Bool {
        game.cinematicCamera.isPlaying
    }

    public func applyExplosionDamage(
        _ amount: Float, to target: ReferenceKey, from owner: ReferenceKey?
    ) -> Bool {
        blasts.applyExplosionDamage(amount, to: target, from: owner)
    }

    public func queueExplosionHit(_ hit: ScriptHitEvent) {
        blasts.queueExplosionHit(hit)
    }

    public func passExplosionCause(_ cause: ReferenceKey, to object: ReferenceKey) {
        blasts.passExplosionCause(cause, to: object)
    }

    public func causeSet(on explosion: ReferenceKey) -> ReferenceKey? {
        blasts.causeSet(on: explosion)
    }

    public func castExplosionEnchantment(
        _ enchantment: ReferenceKey, from shooter: ReferenceKey?, on targets: [ReferenceKey]
    ) -> [ReferenceKey] {
        hosts.magicWorld.castEnchantment(
            enchantment, from: blasts.actor(shooter), on: targets
        )
    }

    public func playExplosionSound(_ sound: ReferenceKey, at position: SIMD3<Float>) {
        blasts.playExplosionSound(sound, at: position)
    }

    public func noteExplosionSound(owner: ReferenceKey, level: UInt32?, at position: SIMD3<Float>) {
        blasts.noteExplosionSound(owner: owner, level: level, at: position)
    }

    public func startExplosionImageSpace(
        _ modifier: ReferenceKey, strength: Float, target: SIMD3<Float>?, model: String?
    ) {
        blasts.startExplosionImageSpace(modifier, strength: strength, target: target, model: model)
    }

    public func placeExplosionHazard(
        _ hazard: ReferenceKey, at position: SIMD3<Float>, cause: ReferenceKey?
    ) -> Bool {
        blasts.placeExplosionHazard(hazard, at: position, cause: cause)
    }

    public func explosionModelState(_ path: String) -> ExplosionModelState {
        hosts.effects.explosionModelState(path)
    }

    public func showExplosionModel(
        _ path: String, at position: SIMD3<Float>, seconds: Float
    ) {
        blasts.showExplosionModel(path, at: position, seconds: seconds)
    }

    public func projectileAndFlashLights() -> [RenderPointLight] {
        blasts.projectileAndFlashLights() + frames.frameLooks.runeLights()
            + heldLights().map(\.light)
    }

    public func heldLights() -> [HeldLight] {
        EffectsHeldLightsAdapter(game: hosts, placement: effectPlacement).heldLights()
    }

    public func renderLight(
        _ key: ReferenceKey, at position: SIMD3<Float>, strength: Float
    ) -> RenderPointLight? {
        blasts.renderLight(key, at: position, strength: strength)
    }

    public func showMuzzleFlash(
        _ visuals: ProjectileVisuals, at position: SIMD3<Float>, along direction: SIMD3<Float>
    ) {
        blasts.showMuzzleFlash(visuals, at: position, along: direction)
    }

    public func showExplosionLight(
        _ light: ReferenceKey, at position: SIMD3<Float>, seconds: Float
    ) {
        blasts.showExplosionLight(light, at: position, seconds: seconds)
    }

    public func playExplosionImpact(_ dataSet: ReferenceKey, at position: SIMD3<Float>) {
        blasts.playExplosionImpact(dataSet, at: position)
    }

    public func explosionObstruction(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Float? {
        blasts.explosionObstruction(from: start, to: end)
    }

    public func explosionObjects(within radius: Float, of center: SIMD3<Float>) -> [MeleeTarget] {
        blasts.explosionObjects(within: radius, of: center)
    }

    public func coneObjects(overlapping bounds: ModelBounds) -> [ConeObject] {
        blasts.coneObjects(overlapping: bounds)
    }

    public func formsHaveKeyword(_ forms: [ReferenceKey], keyword: ReferenceKey) -> Bool {
        blasts.formsHaveKeyword(forms, keyword: keyword)
    }

    public func applyDestructionDamage(
        _ amount: Float, to object: ReferenceKey, by attacker: ReferenceKey?
    ) -> Bool {
        blasts.applyDestructionDamage(amount, to: object, by: attacker)
    }

    public var objectDangers: [ReferenceKey: ObjectDanger] {
        state.burns.dangers
    }

    public func placeExplosionObject(_ placement: ExplosionObjectPlacement) -> Bool {
        blasts.placeExplosionObject(placement)
    }

    public func applyPhysicsDestruction(_ amount: Float, to object: ReferenceKey) -> Bool {
        blasts.applyDestructionDamage(amount, to: object, by: nil)
    }

    public var effectCamera: VisualEffectRuntime.CameraPose? {
        effectPlacement.effectCamera
    }

    public func effectTransform(of actor: ReferenceKey) -> float4x4? {
        effectPlacement.effectTransform(of: actor)
    }

    public func effectBones(of actor: ReferenceKey) -> [String: float4x4] {
        effectPlacement.effectBones(of: actor)
    }

    public func beamAim(of caster: ReferenceKey) -> SIMD3<Float>? {
        hosts.magicWorld.aimDirection(of: caster)
    }

    public func effectBoneSegments(of actor: ReferenceKey) -> ParticleBoneSegments? {
        effectPlacement.effectBoneSegments(of: actor)
    }

    public func effectCentre(of reference: ReferenceKey) -> SIMD3<Float>? {
        effectPlacement.effectCentre(of: reference)
    }

    public func membraneTarget(of actor: ReferenceKey) -> MembraneTarget? {
        effectPlacement.membraneTarget(of: actor)
    }

    public func stacksMembranes(on actor: ReferenceKey) -> Bool {
        race(of: actor)?.flags.contains(.stacksMembranes) == true
    }

    public func hasActiveEffect(_ magicEffect: ReferenceKey, on actor: ReferenceKey) -> Bool {
        hosts.worldState.component(ActiveEffectState.self, for: actor)?
            .hasAwakeEffect(magicEffect) == true
    }

    public func detonateEffectExplosion(_ explosion: ReferenceKey, at position: SIMD3<Float>) {
        effectPlacement.detonateEffectExplosion(explosion, at: position)
    }

    public func detonateEffectExplosion(_ blast: EffectExplosion) {
        effectPlacement.detonateEffectExplosion(blast)
    }

    public func resetHealthCues() {
        effectPlacement.resetHealthCues()
    }

    public func removeWeatherEffects() {
        state.weatherEffects = []
        hosts.effects.removeWeatherEffects()
    }

    public func fadeOutHealthCues() {
        effectPlacement.fadeOutHealthCues()
    }
}
