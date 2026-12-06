import OpenSkyActorPresentation
public import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
public import OpenSkyBehavior
import OpenSkyCamera
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyEffects
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyNavigation
import OpenSkyPerceptionInterface
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
public import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

extension CombatWorldAdapter: CombatWorld {}

/// Witnesses that forward to the narrow parts of `CombatWorldAdapter`.
extension CombatWorldAdapter {
    public func castingFacts(of key: ReferenceKey) -> CombatCastingFacts? {
        WitnessReads(owner: self).castingFacts(of: key)
    }

    @discardableResult
    public func shout(_ spell: ReferenceKey, by key: ReferenceKey) -> Bool {
        spellCasts.shout(spell, by: key)
    }

    @discardableResult
    public func beginCast(_ spell: ReferenceKey, by key: ReferenceKey) -> Bool {
        spellCasts.beginCast(spell, by: key)
    }

    @discardableResult
    public func releaseCast(by key: ReferenceKey) -> Bool {
        spellCasts.releaseCast(by: key)
    }

    public func cancelCast(by key: ReferenceKey) {
        spellCasts.cancelCast(by: key)
    }

    public func impactMaterial(of actor: ReferenceKey) -> FormID? {
        impactEffects.impactMaterial(of: actor)
    }

    public func unarmedImpactDataSet(of actor: ReferenceKey) -> FormID? {
        impactEffects.raceDetails(of: actor)?.impactDataSet
    }

    public func actorFlies(_ actor: ReferenceKey) -> Bool {
        impactEffects.actorFlies(actor)
    }

    public func actorIsChild(_ actor: ReferenceKey) -> Bool {
        impactEffects.actorIsChild(actor)
    }

    public func attacks(of key: ReferenceKey) -> [RaceAttack] {
        impactEffects.attacks(of: key)
    }

    public func attackData(of key: ReferenceKey, event: String) -> RaceAttack.Properties? {
        impactEffects.attackData(of: key, event: event)
    }

    public func attackTravel(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Float {
        attackClips.attackTravel(of: key, right: right, left: left)
    }

    public func forwardHalfSize(of key: ReferenceKey) -> Float? {
        attackClips.forwardHalfSize(of: key)
    }

    public func attackDisease(of key: ReferenceKey) -> ReferenceKey? {
        spellCasts.disease(among: impactEffects.attackSpells(of: key))
    }

    @discardableResult
    public func contractDisease(_ disease: ReferenceKey, on key: ReferenceKey) -> Bool {
        spellCasts.contractDisease(disease, on: key)
    }

    public func canBeKilled(_ target: ReferenceKey, by attacker: ReferenceKey) -> Bool {
        impactEffects.canBeKilled(target, by: attacker)
    }

    public func startKillMove(_ attempt: KillMoveAttempt) -> Bool {
        impactEffects.startKillMove(attempt)
    }

    public func isInKillMove(_ key: ReferenceKey) -> Bool {
        impactEffects.isInKillMove(key)
    }

    public var reporter: any CombatReporting {
        reports
    }

    public var perks: any CombatPerkReads {
        actorFacts
    }

    public var gearReads: any CombatGearReads {
        gear
    }

    public var playerAttacker: MeleeAttacker? {
        actorFacts.playerAttacker
    }

    public var playerShooter: ProjectileShooter? {
        actorFacts.playerShooter
    }

    public var playerViewFOVYRadians: Float? {
        actorFacts.playerViewFOVYRadians
    }

    public var playerViewAspect: Float? {
        actorFacts.playerViewAspect
    }

    public var playerMount: ReferenceKey? {
        actorFacts.playerMount
    }

    public var playerRuns: Bool {
        actorFacts.playerRuns
    }

    public func residentActors() -> [CombatActorObservation] {
        actorFacts.residentActors()
    }

    public func residentActor(key: ReferenceKey) -> CombatActorObservation? {
        actorFacts.residentActor(key: key)
    }

    public func selectedActor() -> ReferenceKey? {
        actorFacts.selectedActor()
    }

    public func hostility(of key: ReferenceKey) -> ActorHostility {
        actorFacts.hostility(of: key)
    }

    public func isMember(_ key: ReferenceKey, of faction: ReferenceKey) -> Bool {
        (actorFacts.game.factions.runtime?.rank(of: key, in: faction) ?? -1) >= 0
    }

    public func aggroRadius(of key: ReferenceKey) -> AggroRadius? {
        actorFacts.aggroRadius(of: key)
    }

    public func sayWarning(by key: ReferenceKey, to target: ReferenceKey) {
        reports.sayWarning(by: key, to: target)
    }

    public func sayBash(by key: ReferenceKey, to target: ReferenceKey) {
        reports.sayBash(by: key, to: target)
    }

    @discardableResult
    public func setHostility(_ hostility: ActorHostility, on key: ReferenceKey) -> Bool {
        actorFacts.setHostility(hostility, on: key)
    }

    public func awareness(
        of observer: ReferenceKey,
        toward target: ReferenceKey
    ) -> CombatAwareness {
        WitnessReads(owner: self).awareness(of: observer, toward: target)
    }

    public func actorValues(of key: ReferenceKey) -> ((Int32) -> Float?)? {
        actorFacts.actorValues(of: key)
    }

    public var isInInterior: Bool {
        actorFacts.isInInterior
    }

    public func combatStyle(of key: ReferenceKey) -> CombatStyleTuning? {
        actorFacts.combatStyle(of: key, packageStyle: motion.packageCombatStyle(of: key))
    }

    public func health(of key: ReferenceKey) -> (current: Float, maximum: Float)? {
        actorFacts.health(of: key)
    }

    public func actorName(of key: ReferenceKey) -> String? {
        actorFacts.actorName(of: key)
    }

    @discardableResult
    public func damageHealth(by amount: Float, of key: ReferenceKey) -> Bool {
        actorFacts.damageHealth(by: amount, of: key, stages: frames.hosts.scripts.bridge)
    }

    public func ownsPerk(editorID: String, on key: ReferenceKey) -> Bool {
        actorFacts.ownsPerk(editorID: editorID, on: key)
    }

    public func ownsPerkEntry(at entryPoint: PerkEntryPoint, on key: ReferenceKey) -> Bool {
        actorFacts.ownsPerkEntry(at: entryPoint, on: key)
    }

    public func damageStamina(by amount: Float, of key: ReferenceKey) {
        actorFacts.damageStamina(by: amount, of: key)
    }

    public func pauseBowZoomStamina() {
        actorFacts.pauseBowZoomStamina()
    }

    public func level(of key: ReferenceKey) -> Int? {
        actorFacts.level(of: key)
    }

    public func spellHealthDamage(_ spell: SpellPayload) -> Float {
        WitnessReads(owner: self).spellHealthDamage(spell)
    }

    public func reaction(of observer: ReferenceKey, toward target: ReferenceKey) -> ActorReaction? {
        actorFacts.reaction(of: observer, toward: target)
    }

    public func isHostile(_ observer: ReferenceKey, toward target: ReferenceKey) -> Bool {
        actorFacts.isHostile(observer, toward: target)
    }

    public func packageWeaponDrawnActors() -> Set<ReferenceKey> {
        motion.packageWeaponDrawnActors()
    }

    public func packageIgnoresCombat(_ key: ReferenceKey) -> Bool {
        motion.packageIgnoresCombat(key)
    }

    public func weaponLaunchPoint(of key: ReferenceKey) -> SIMD3<Float>? {
        impactEffects.weaponLaunchPoint(of: key)
    }

    public func isPlayerTeammate(_ key: ReferenceKey) -> Bool {
        reports.isPlayerTeammate(key)
    }

    public func crimeStanding(
        of actor: ReferenceKey, judgedBy helper: ReferenceKey
    ) -> CombatCrimeStanding {
        WitnessReads(owner: self).crimeStanding(of: actor, judgedBy: helper)
    }

    public func isGuard(_ key: ReferenceKey) -> Bool {
        reports.isGuard(key)
    }

    public func attacksPlayerOnSightForCrimes(_ key: ReferenceKey) -> Bool {
        reports.attacksPlayerOnSightForCrimes(key)
    }

    public func isKnockedDown(_ key: ReferenceKey) -> Bool {
        motion.isKnockedDown(key)
    }

    @discardableResult
    public func moveActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> Bool {
        motion.moveActor(key, to: point)
    }

    @discardableResult
    public func moveActor(
        _ key: ReferenceKey,
        to point: SIMD3<Float>,
        pace: CombatPace?
    ) -> Bool {
        motion.moveActor(key, to: point, pace: pace)
    }

    public func faceActor(_ key: ReferenceKey, toward point: SIMD3<Float>) {
        motion.faceActor(key, toward: point)
    }

    public func lookActor(_ key: ReferenceKey, at target: ReferenceKey?, seconds: Float?) {
        motion.game.headTracking.setLookTarget(target, for: key, seconds: seconds)
    }

    public func stopActor(_ key: ReferenceKey) {
        motion.stopActor(key)
    }

    public func resumePackage(for key: ReferenceKey) {
        motion.resumePackage(for: key)
    }

    @discardableResult
    public func raisePlayerGraphEvent(_ name: String) -> Bool {
        motion.raisePlayerGraphEvent(name)
    }

    public func writePlayerGraphVariable(_ value: BehaviorVariableValue, named name: String) {
        motion.writePlayerGraphVariable(value, named: name)
    }

    @discardableResult
    public func raiseActorGraphEvent(_ name: String, on key: ReferenceKey) -> Bool {
        motion.raiseActorGraphEvent(name, on: key)
    }

    public func actorGraphVariable(
        named name: String, on key: ReferenceKey
    ) -> BehaviorVariableValue? {
        motion.actorGraphVariable(named: name, on: key)
    }

    public func writeActorGraphVariable(
        _ value: BehaviorVariableValue, named name: String, on key: ReferenceKey
    ) {
        motion.writeActorGraphVariable(value, named: name, on: key)
    }

    public func recordHealthHit(_ hit: CombatHitRecord, on key: ReferenceKey) {
        motion.recordHealthHit(hit, on: key)
    }

    public func struckBodyPart(
        of target: ReferenceKey, at point: SIMD3<Float>?, from attacker: ReferenceKey?
    ) -> StruckBodyPart? {
        impactEffects.struckBodyPart(of: target, at: point, from: attacker)
    }

    public func baseActorValue(at index: Int32, of key: ReferenceKey) -> Float? {
        actorFacts.baseActorValue(at: index, of: key)
    }

    public func damageActorValue(at index: Int32, by amount: Float, of key: ReferenceKey) {
        actorFacts.damageActorValue(at: index, by: amount, of: key)
    }

    public func impact(dataSet: FormID, material: FormID?) -> ResolvedMeleeImpact? {
        WitnessReads(owner: self).impact(dataSet: dataSet, material: material)
    }

    public func impact(dataSetEditorID: String, material: FormID?) -> ResolvedMeleeImpact? {
        WitnessReads(owner: self).impact(dataSetEditorID: dataSetEditorID, material: material)
    }

    public func playImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>) {
        motion.playImpact(impact, at: position)
    }

    public func playImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>, gain: Float) {
        motion.playImpact(impact, at: position, gain: gain)
    }

    public func sweep(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
        motion.sweep(query)
    }

    public func groundHit(
        from point: SIMD3<Float>, along direction: SIMD3<Float>, within reach: Float
    ) -> TerrainRayHit? {
        motion.groundHit(from: point, along: direction, within: reach)
    }

    public func residentCells() -> Set<CellSceneLocation> {
        motion.residentCells()
    }

    public func cellLocation(of key: ReferenceKey) -> CellSceneLocation? {
        motion.cellLocation(of: key)
    }

    public func spawn(
        _ reference: ReferenceSpawnState,
        in location: CellSceneLocation
    ) -> ReferenceKey? {
        motion.spawn(reference, in: location)
    }

    public func destructibleObjects(within radius: Float, of center: SIMD3<Float>)
        -> [MeleeTarget]
    {
        motion.destructibleObjects(within: radius, of: center)
    }

    public func damageDestructible(_ object: ReferenceKey, amount: Float) -> Bool {
        motion.damageDestructible(object, amount: amount)
    }

    public func destructibleKey(reference: FormID) -> ReferenceKey? {
        motion.destructibleKey(reference: reference)
    }

    public var bodyTransients: CombatTransientCounts {
        motion.bodyTransients
    }

    public func trimBodyTransients(to limits: CombatTransientLimits) -> CombatTransientCounts {
        motion.trimBodyTransients(to: limits)
    }

    public func run(_ commands: [CombatCommand]) {
        outcomes.run(commands)
    }
}

extension CombatWorldAdapter {
    /// Reads casting, awareness, crime and impact facts for combat.
    struct WitnessReads {
        let owner: CombatWorldAdapter

        func castingFacts(of key: ReferenceKey) -> CombatCastingFacts? {
            CombatSpellCastsAdapter.CastingFactsReads(game: owner.spellCasts.game)
                .castingFacts(of: key)
        }

        func awareness(
            of observer: ReferenceKey,
            toward target: ReferenceKey
        ) -> CombatAwareness {
            owner.actorFacts.awareness(of: observer, toward: target)
        }

        func spellHealthDamage(_ spell: SpellPayload) -> Float {
            owner.spellCasts.game.magic.healthDamage(of: spell)
        }

        func crimeStanding(
            of actor: ReferenceKey, judgedBy helper: ReferenceKey
        ) -> CombatCrimeStanding {
            owner.reports.crimeStanding(of: actor, judgedBy: helper)
        }

        func impact(dataSet: FormID, material: FormID?) -> ResolvedMeleeImpact? {
            let game = owner.game
            return game.combatRecords?.footstepStore.flatMap {
                MeleeImpactResolver(footsteps: $0).resolve(dataSet: dataSet, material: material)
            }
        }

        func impact(dataSetEditorID: String, material: FormID?) -> ResolvedMeleeImpact? {
            let game = owner.game
            guard
                let impacts = game.combatRecords?.footstepStore
                    .map(MeleeImpactResolver.init(footsteps:)),
                let set = impacts.dataSet(editorID: dataSetEditorID)
            else { return nil }
            return impacts.resolve(dataSet: set, material: material)
        }
    }
}
