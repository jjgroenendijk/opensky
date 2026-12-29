import Foundation
import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyEffects
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagic
public import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyNavigation
public import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Witnesses that forward to the narrow parts of `MagicWorldAdapter`.
extension MagicWorldAdapter {
    @discardableResult
    public func staggerActor(_ key: ReferenceKey, magnitude: Float) -> Bool {
        archetypeEffects.staggerActor(key, magnitude: magnitude)
    }

    public func incomingStagger(_ strength: Float, on key: ReferenceKey) -> Float {
        perkModified(
            strength, at: .modIncomingStagger, on: key,
            given: (PerkEvaluationSubjects(owner: key), ConditionContext())
        )
    }

    public func cloakTargets(around key: ReferenceKey, radius: Float) -> [ReferenceKey] {
        archetypeEffects.cloakTargets(around: key, radius: radius)
    }

    public func knock(
        _ targets: [ReferenceKey],
        awayFrom source: ReferenceKey,
        by payload: SpellPayload
    ) {
        archetypeEffects.knock(targets, awayFrom: source, by: payload)
    }

    public func actorHasKeyword(_ editorID: String, on holder: ActorValueHolder) -> Bool {
        archetypeEffects.actorHasKeyword(editorID, on: holder)
    }

    public func itemHasKeyword(_ editorID: String, on item: FormID) -> Bool {
        archetypeEffects.itemHasKeyword(editorID, on: item)
    }

    public func enchantment(_ base: ResolvedEnchantment, fits item: FormID) -> Bool {
        archetypeEffects.enchantment(base, fits: item)
    }

    @discardableResult
    public func fireSpellProjectile(_ payload: SpellPayload) -> Bool {
        spellDelivery.fireSpellProjectile(payload)
    }

    public func isLoaded(_ key: ReferenceKey) -> Bool {
        spellDelivery.scripted.isLoaded(key)
    }

    public func castingPoint(of key: ReferenceKey) -> SIMD3<Float>? {
        spellDelivery.scripted.castingPoint(of: key)
    }

    public func combatTarget(of key: ReferenceKey) -> ReferenceKey? {
        game.combat.loop?.combatTarget(of: key)
    }

    @discardableResult
    public func fireScriptedProjectile(
        _ payload: SpellPayload, from source: ReferenceKey, toward target: ReferenceKey?
    ) -> Bool {
        spellDelivery.scripted.fire(payload, from: source, toward: target)
    }

    public func scriptedAim(
        from source: ReferenceKey, toward target: ReferenceKey?, within range: Float
    ) -> SpellAim {
        spellDelivery.scripted.aim(from: source, toward: target, within: range)
    }

    public func launchesFlame(_ payload: SpellPayload) -> Bool {
        spellDelivery.launchProfile(of: payload)?.kind == .flame
    }

    public func relaunchInterval(of payload: SpellPayload) -> Float? {
        spellDelivery.launchProfile(of: payload)
            .map(\.visuals.relaunchInterval)
            .flatMap { $0 > 0 ? $0 : nil }
    }

    public func reportEffectHit(_ hit: EffectHitNote) {
        spellDelivery.hitReports.reportEffectHit(hit)
    }

    public func aimedSpellTarget(within range: Float, for caster: ReferenceKey) -> SpellAim {
        spellDelivery.aimedSpellTarget(within: range, for: caster)
    }

    public func chainEffects(of payload: SpellPayload) -> Set<FormID> {
        spellDelivery.handAiming.chainEffects(of: payload)
    }

    public func handAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        spellDelivery.handAim(within: range, of: payload)
    }

    public func targetActorAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        spellDelivery.handAiming.targetActorAim(within: range, of: payload)
    }

    public func touchTarget(of caster: ReferenceKey) -> ReferenceKey? {
        spellDelivery.handAiming.touchTarget(of: caster)
    }

    public func aimedLocationTarget(within range: Float, of payload: SpellPayload) -> SpellAim {
        spellDelivery.handAiming.aim(within: range, of: payload, landsAtFeet: true)
    }

    public func castFailSound(shout: Bool) -> FormID? {
        spellDelivery.castFailSound(shout: shout)
    }

    public func shoutCooldown(recovery: Float, multiplier: Float) -> Float {
        ShoutCore.cooldown(recovery: recovery, multiplier: multiplier)
    }

    public func spellLaunch(of payload: SpellPayload) -> SpellLaunch? {
        spellDelivery.spellLaunch(of: payload)
    }

    public func castReach(within range: Float) -> Float {
        spellDelivery.castReach(within: range)
    }

    public func actor(_ target: ReferenceKey, faces source: ReferenceKey) -> Bool {
        spellDelivery.actor(target, faces: source)
    }

    public func point(_ point: SIMD3<Float>, canSee target: ReferenceKey) -> Bool {
        spellDelivery.point(point, canSee: target)
    }

    public func keyword(editorID: String) -> ReferenceKey? {
        spellDelivery.keyword(editorID: editorID)
    }

    public func runeTriggers(for caster: ReferenceKey) -> [MeleeTarget] {
        spellDelivery.runeTriggers(for: caster)
    }

    public func spellHitCandidates() -> [MeleeTarget] {
        spellDelivery.spellHitCandidates()
    }

    public var isOutdoors: Bool {
        spellDelivery.isOutdoors
    }

    public func runeBody(of payload: SpellPayload) -> RuneBody {
        spellDelivery.runeReads.body(of: payload)
    }

    public func runeCell(at position: SIMD3<Float>) -> CellSceneLocation? {
        spellDelivery.runeReads.cell(at: position)
    }

    public func isCellLoaded(_ cell: CellSceneLocation) -> Bool {
        spellDelivery.runeReads.isLoaded(cell)
    }

    public func isGhost(_ actor: ReferenceKey) -> Bool {
        spellDelivery.runeReads.isGhost(actor)
    }

    public func touchRunes(_ touch: RuneTouch) {
        game.magic.touchRunes(touch)
    }

    public func navmeshPoint(near point: SIMD3<Float>, within radius: Float) -> SIMD3<Float>? {
        spellDelivery.navmeshPoint(near: point, within: radius)
    }

    public func commandActor(_ actor: ReferenceKey, for caster: ReferenceKey) {
        heldMagic.commandActor(actor, for: caster)
    }

    public var playerRace: FormID? {
        heldMagic.playerRace
    }

    public func aliasSpells(of key: ReferenceKey) -> Set<ReferenceKey> {
        heldMagic.aliasSpells(of: key)
    }

    public func putWeaponsAway(of key: ReferenceKey) {
        heldMagic.putWeaponsAway(of: key)
    }

    public func markEaten(_ key: ReferenceKey) {
        heldMagic.markEaten(key)
    }

    public func aimRay(of key: ReferenceKey) -> MagicAimRay? {
        heldMagic.aimRay(of: key)
    }

    public func aimDirection(of key: ReferenceKey) -> SIMD3<Float>? {
        aimRay(of: key)?.direction
    }

    public var bodyHolds: any MagicHeldBodyWorld {
        heldBodies
    }

    public func guidePath(for caster: ReferenceKey) -> MagicGuidePath {
        heldMagic.guidePath(for: caster)
    }

    @discardableResult
    public func placeHazard(
        _ hazard: ReferenceKey, at point: SIMD3<Float>, along direction: SIMD3<Float>,
        madeBy maker: HazardMaker
    ) -> Bool {
        MagicHazardPlacement(game: hazardHost)
            .placeHazard(hazard, at: point, along: direction, madeBy: maker)
    }

    public func perkChoices(
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        subjects: PerkEvaluationSubjects,
        seams: ConditionContext
    ) -> [PerkEntryPointChoice] {
        summonedActors.perkChoices(at: entryPoint, on: key, subjects: subjects, seams: seams)
    }

    public func summonActor(_ base: FormID, at aim: SummonAim, for caster: ReferenceKey)
        -> ReferenceKey?
    {
        summonedActors.summonActor(base, at: aim, for: caster)
    }

    public func reanimate(_ corpse: ReferenceKey, for caster: ReferenceKey) -> Bool {
        summonedActors.reanimate(corpse, for: caster)
    }

    public func isActorDead(_ key: ReferenceKey) -> Bool {
        summonedActors.isActorDead(key)
    }

    public var shoutKnowledge: ShoutKnowledge {
        summonedActors.shoutKnowledge
    }

    public func changeShoutKnowledge(_ change: ShoutKnowledgeChange) {
        summonedActors.changeShoutKnowledge(change)
    }

    public var gameDaysPassed: Float {
        worldFacts.gameDaysPassed
    }

    public func globalValue(editorID: String) -> Float? {
        worldFacts.globalValue(editorID: editorID)
    }

    public var inventory: (any InventoryAccess)? {
        worldFacts.inventory
    }

    public var equipment: (any EquipmentAccess)? {
        worldFacts.equipment
    }

    @discardableResult
    public func reportSkillUse(_ use: SkillUseEvent) -> Float {
        worldFacts.reportSkillUse(use)
    }

    public func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder? {
        worldFacts.actorValueHolder(for: key)
    }

    public func regeneratingHolders() -> [ActorValueHolder] {
        worldFacts.regeneratingHolders()
    }

    public func nearestActorValueHolder() -> ActorValueHolder? {
        worldFacts.nearestActorValueHolder()
    }

    public func residentActorKeys() -> [ReferenceKey] {
        worldFacts.residentActorKeys()
    }

    public func weaponsDrawn(of key: ReferenceKey) -> Bool {
        worldFacts.weaponsDrawn(of: key)
    }

    public func actorName(_ holder: ActorValueHolder) -> String {
        worldFacts.actorName(holder)
    }

    public func displayName(of holder: ActorValueHolder) -> String? {
        worldFacts.displayName(of: holder)
    }

    public func itemName(_ item: FormID) -> String {
        worldFacts.itemName(item)
    }

    public func carriedName(_ item: FormID) -> String {
        worldFacts.carriedName(item)
    }

    public func conditionText(
        of function: UInt16,
        parameter: UInt32,
        in context: ConditionContext
    ) -> String {
        worldFacts.conditionText(of: function, parameter: parameter, in: context)
    }

    public func playerAteIngredient(_ item: FormID) {
        worldFacts.playerAteIngredient(item)
    }

    public func postNotification(_ text: String) {
        worldFacts.postNotification(text)
    }

    public func announceSpellLearned(_ name: String) {
        worldFacts.announceSpellLearned(name)
    }

    public func raiseSkillFromBook(_ skill: Int32, points: Int) -> Int {
        worldFacts.raiseSkillFromBook(skill, points: points)
    }

    public func perkModified(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        given conditions: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
    ) -> Float {
        worldFacts.perkModified(value, at: entryPoint, on: key, given: conditions)
    }
}
