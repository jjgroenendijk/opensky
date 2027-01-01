import OpenSkyActorPresentation
public import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyBehavior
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
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CombatWorldAdapter: CombatWorld {}

/// Witnesses that forward to the narrow parts of `CombatWorldAdapter`.
extension CombatWorldAdapter {
    public var movement: any CombatActorMotion {
        motion
    }

    public func combatAimPoint(
        at target: ReferenceKey, by shooter: ReferenceKey, aimsLow: Bool
    ) -> SIMD3<Float>? {
        motion.combatAimPoint(at: target, by: shooter, aimsLow: aimsLow)
    }

    public func combatAimDrifts(
        at target: ReferenceKey, by shooter: ReferenceKey
    ) -> [SIMD3<Float>] {
        motion.combatAimDrifts(at: target, by: shooter)
    }

    public var magic: any CombatMagicPort {
        CombatMagicAdapter(game: spellCasts.game)
    }

    public func spellLaunch(of spell: ReferenceKey, by key: ReferenceKey) -> SpellLaunch? {
        spellCasts.spellLaunch(of: spell, by: key)
    }

    public func impactMaterial(of actor: ReferenceKey) -> FormID? {
        impactEffects.impactMaterial(of: actor)
    }

    public func bleeds(
        _ actor: ReferenceKey, struckBy attacker: ReferenceKey?, at point: SIMD3<Float>? = nil
    ) -> Bool {
        impactEffects.bleeds(actor, struckBy: attacker, at: point)
    }

    public func unarmedImpactDataSet(of actor: ReferenceKey) -> FormID? {
        WitnessReads(owner: self).unarmedImpactDataSet(of: actor)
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

    public func referenceScale(of key: ReferenceKey) -> Float {
        actorFacts.referenceScale(of: key)
    }

    public func attackEvents(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Set<String>? {
        attackClips.attackEvents(of: key, right: right, left: left)
    }

    public func attackClips(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> [String: AttackClipReach]? {
        attackClips.attackClips(of: key, right: right, left: left)
    }

    public func attackTravel(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Float {
        attackClips.attackTravel(of: key, right: right, left: left)
    }

    public func flatHalfSize(of key: ReferenceKey) -> SIMD2<Float>? {
        attackClips.flatHalfSize(of: key)
    }

    public func attackDisease(of key: ReferenceKey, event: String) -> ReferenceKey? {
        guard let spell = impactEffects.attackData(of: key, event: event)?.spell else { return nil }
        return spellCasts.disease(spell)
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

    public func feelsNoPain(_ key: ReferenceKey) -> Bool {
        CombatPainAdapter(game: frames.hosts).feelsNoPain(key)
    }

    public func takesDamage(_ key: ReferenceKey) -> Bool {
        actorFacts.takesDamage(key)
    }

    public func isInKillMove(_ key: ReferenceKey) -> Bool {
        impactEffects.isInKillMove(key)
    }

    public func usesFurniture(_ key: ReferenceKey) -> Bool {
        impactEffects.usesFurniture(key)
    }

    public var reporter: any CombatReporting {
        reports
    }

    public var perks: any CombatPerkReads {
        actorFacts
    }

    public var pickups: any CombatPickupPort {
        CombatPickupAdapter(
            game: frames.hosts, raceFlags: impactEffects.raceFlags, weaponRule: gear.weaponRule
        )
    }

    public var groups: any CombatGroupWorld {
        CombatGroupsAdapter(game: frames.hosts)
    }

    public var search: any CombatSearchWorld {
        CombatSearchAdapter(game: frames.hosts)
    }

    public var flight: any CombatFlightWorld {
        CombatFlightAdapter(
            game: frames.hosts, search: CombatSearchAdapter(game: frames.hosts)
        )
    }

    public var peace: any CombatPeaceWorld {
        CombatPeaceAdapter(game: frames.hosts)
    }

    public var witnesses: any CombatWitnessWorld {
        CombatWitnessAdapter(
            game: frames.hosts, groups: CombatGroupsAdapter(game: frames.hosts)
        )
    }

    public var gearReads: any CombatGearReads {
        gear
    }

    public var playerAttacker: MeleeAttacker? {
        var attacker = actorFacts.playerAttacker
        attacker?.isSneaking = game.player.isSneaking
        return attacker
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

    public var playerLockedTarget: ReferenceKey? {
        actorFacts.playerLockedTarget
    }

    public var playerMount: ReferenceKey? {
        actorFacts.playerMount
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
        WitnessReads(owner: self).isMember(key, of: faction)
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
        WitnessReads(owner: self).damageHealth(by: amount, of: key)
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

    public func payAttackStamina(_ cost: Float, of key: ReferenceKey) {
        actorFacts.payAttackStamina(cost, of: key)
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

    public func launchNodePoint(of key: ReferenceKey, named name: String) -> SIMD3<Float>? {
        impactEffects.launchNodePoint(of: key, named: name)
    }

    public func bodyPartNode(of actor: ReferenceKey, type: UInt8) -> String? {
        impactEffects.bodyPartNode(of: actor, type: type)
    }

    public func ignoresFriendlyHits(_ key: ReferenceKey) -> Bool {
        reports.ignoresFriendlyHits(key)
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

    public func raceBehaviourFlags(of key: ReferenceKey) -> RaceProperties.Flags2 {
        impactEffects.raceDetails(of: key)?.properties?.behaviourFlags ?? []
    }

    public func attacksPlayerOnSightForCrimes(_ key: ReferenceKey) -> Bool {
        reports.attacksPlayerOnSightForCrimes(key)
    }

    public func struckBodyPart(
        of target: ReferenceKey, closestTo point: SIMD3<Float>
    ) -> StruckBodyPart? {
        impactEffects.struckBodyPart(of: target, closestTo: point)
    }

    public func bodyStrike(on target: ReferenceKey, along line: RaySegment) -> ActorBodyStrike? {
        impactEffects.game.ragdoll.bodyStrike(on: target, along: line)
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

    public func run(_ commands: [CombatCommand]) {
        outcomes.run(commands)
    }
}

extension CombatWorldAdapter {
    /// Reads casting, awareness, crime and impact facts for combat.
    struct WitnessReads {
        let owner: CombatWorldAdapter

        func damageHealth(by amount: Float, of key: ReferenceKey) -> Bool {
            let scripts = owner.frames.hosts.scripts
            return owner.actorFacts.damageHealth(by: amount, of: key, stages: scripts.bridge)
        }

        func isMember(_ key: ReferenceKey, of faction: ReferenceKey) -> Bool {
            (owner.actorFacts.game.factions.runtime?.rank(of: key, in: faction) ?? -1) >= 0
        }

        func unarmedImpactDataSet(of actor: ReferenceKey) -> FormID? {
            owner.impactEffects.raceDetails(of: actor)?.impactDataSet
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

extension CombatWorldAdapter {
    public func startHitShader(on reference: ReferenceKey, distance: Float) {
        CombatPainAdapter(game: frames.hosts).flashHitShader(
            on: reference, distance: distance, settings: frames.hosts.combat.painSettings
        )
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

    public func sweep(_ query: ShapeSweepQuery, meeting layers: Set<UInt8>?) -> ShapeSweepHit? {
        motion.sweep(query, meeting: layers)
    }
}
