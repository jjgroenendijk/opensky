// A fake `MagicWorld` for the coordinator suite.
// Every answer is a stored value and every call is recorded.

import OpenSkyActorsInterface
import OpenSkyConditions
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import simd

@MainActor
final class FakeMagicWorld: MagicWorld {
    var gameDaysPassed: Float = 0
    /// Globals by editor ID.
    var globals: [String: Float] = [:]
    var inventory: (any InventoryAccess)?
    var equipment: (any EquipmentAccess)?
    var residents: [ReferenceKey] = []
    var aim = SpellAim.none
    var canFireProjectile = true
    private(set) var firedProjectiles: [SpellPayload] = []
    private(set) var aimRequests: [(range: Float, caster: ReferenceKey)] = []
    private(set) var skillUses: [SkillUseEvent] = []
    /// Every cast, by spell.
    private(set) var spellCasts: [ReferenceKey] = []
    private(set) var probedFunctions: [UInt16] = []
    var nearbyHostiles: [ReferenceKey] = []
    /// Every actor's perks at an entry point, as a factor on the value.
    var perkFactors: [PerkEntryPoint: Float] = [:]
    /// Every actor's perks at an entry point, as a value that replaces the input.
    var perkValues: [PerkEntryPoint: Float] = [:]
    /// The spell each asked entry point had to test.
    private(set) var perkSpells: [PerkEntryPoint: ReferenceKey] = [:]
    private(set) var perkOwners: [PerkEntryPoint: ReferenceKey] = [:]
    /// Items with `ReusableSoulGem`.
    var reusableGems: Set<FormID> = []
    private(set) var bookRaises: [(skill: Int32, points: Int)] = []
    var undead: Set<ReferenceKey> = []
    /// Actors with `ActorTypeNPC`, whose souls are black.
    var npcs: Set<ReferenceKey> = []
    /// Resident actors beside the player.
    var holders: [ReferenceKey: ActorValueHolder] = [:]
    /// The difficulty's factor on the health magic takes, by victim.
    var healthLossFactors: [ReferenceKey: Float] = [:]
    var ghosts: Set<ReferenceKey> = []
    /// Actors that no other actor's hostile effect may harm.
    var spared: Set<ReferenceKey> = []
    private(set) var notifications: [String] = []
    private(set) var cloakRadii: [Float] = []
    private(set) var knocks: [(targets: [ReferenceKey], source: ReferenceKey)] = []
    private(set) var forgottenCatches: [ReferenceKey] = []
    /// Nil stands for the end of a disguise.
    private(set) var disguiseChanges: [ReferenceKey?] = []

    @discardableResult
    func reportSkillUse(_ use: SkillUseEvent) -> Float {
        skillUses.append(use)
        return 0
    }

    func globalValue(editorID: String) -> Float? {
        globals[editorID]
    }

    func caster(_: ReferenceKey, mayHarm target: ReferenceKey) -> Bool {
        !spared.contains(target)
    }

    func healthLossFactor(of victim: ReferenceKey) -> Float {
        healthLossFactors[victim] ?? 1
    }

    func refusesMagic(_ key: ReferenceKey) -> Bool {
        ghosts.contains(key)
    }

    func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder? {
        key == .player ? .player : holders[key]
    }

    /// Living actors with a loaded body, beside the player.
    var bodies: [ActorValueHolder] = []
    var playerRace: FormID?
    var aliasSpells: [ReferenceKey: Set<ReferenceKey>] = [:]

    func regeneratingHolders() -> [ActorValueHolder] {
        [.player] + bodies
    }

    func aliasSpells(of key: ReferenceKey) -> Set<ReferenceKey> {
        aliasSpells[key] ?? []
    }

    func nearestActorValueHolder() -> ActorValueHolder? {
        nil
    }

    func residentActorKeys() -> [ReferenceKey] {
        residents
    }

    var drawnWeapons: Set<ReferenceKey> = []

    func weaponsDrawn(of key: ReferenceKey) -> Bool {
        drawnWeapons.contains(key)
    }

    func actorName(_ holder: ActorValueHolder) -> String {
        holder.key.description
    }

    func carriedName(_ item: FormID) -> String {
        "carried \(item.rawValue)"
    }

    func itemName(_ item: FormID) -> String {
        "item \(item.rawValue)"
    }

    @discardableResult
    func fireSpellProjectile(_ payload: SpellPayload) -> Bool {
        firedProjectiles.append(payload)
        return canFireProjectile
    }

    var launchesFlames = false

    func launchesFlame(_: SpellPayload) -> Bool {
        launchesFlames
    }

    func aimedSpellTarget(within range: Float, for caster: ReferenceKey) -> SpellAim {
        aimRequests.append((range, caster))
        return aim
    }

    // MARK: - Scripted casts

    var unloaded: Set<ReferenceKey> = []
    var castingPoints: [ReferenceKey: SIMD3<Float>] = [:]
    var combatTargets: [ReferenceKey: ReferenceKey] = [:]
    private(set) var scriptedShots: [(source: ReferenceKey, target: ReferenceKey?)] = []

    func isLoaded(_ key: ReferenceKey) -> Bool {
        !unloaded.contains(key)
    }

    func castingPoint(of key: ReferenceKey) -> SIMD3<Float>? {
        castingPoints[key]
    }

    func combatTarget(of key: ReferenceKey) -> ReferenceKey? {
        combatTargets[key]
    }

    func fireScriptedProjectile(
        _ payload: SpellPayload, from source: ReferenceKey, toward target: ReferenceKey?
    ) -> Bool {
        firedProjectiles.append(payload)
        scriptedShots.append((source: source, target: target))
        return true
    }

    func scriptedAim(
        from _: ReferenceKey, toward _: ReferenceKey?, within _: Float
    ) -> SpellAim {
        aim
    }

    /// The sound a failed cast plays; `failSoundShouts` records each ask.
    var failSound: FormID?
    private(set) var failSoundShouts: [Bool] = []

    func castFailSound(shout: Bool) -> FormID? {
        failSoundShouts.append(shout)
        return failSound
    }

    func conditionText(
        of function: UInt16,
        parameter _: UInt32,
        in _: ConditionContext
    ) -> String {
        probedFunctions.append(function)
        return "probed"
    }

    func cloakTargets(around _: ReferenceKey, radius: Float) -> [ReferenceKey] {
        cloakRadii.append(radius)
        return nearbyHostiles
    }

    func knock(_ targets: [ReferenceKey], awayFrom source: ReferenceKey, by _: SpellPayload) {
        knocks.append((targets, source))
    }

    func actorHasKeyword(_ editorID: String, on holder: ActorValueHolder) -> Bool {
        editorID == "ActorTypeNPC" ? npcs.contains(holder.key) : undead.contains(holder.key)
    }

    func postNotification(_ text: String) {
        notifications.append(text)
    }

    var shoutKnowledge = ShoutKnowledge()
    var keywords: [String: ReferenceKey] = [:]
    /// Corpses `reanimate` may raise.
    var dead: Set<ReferenceKey> = []
    private(set) var summoned: [(base: FormID, caster: ReferenceKey)] = []
    private(set) var releasedActors: [CommandedActor] = []

    func summonActor(_ base: FormID, at _: SummonAim, for caster: ReferenceKey)
        -> ReferenceKey?
    {
        summoned.append((base: base, caster: caster))
        return .generated(UInt64(summoned.count))
    }

    func reanimate(_ corpse: ReferenceKey, for _: ReferenceKey) -> Bool {
        dead.remove(corpse) != nil
    }

    func releaseCommandedActor(_ actor: CommandedActor) {
        releasedActors.append(actor)
    }

    func isActorDead(_ key: ReferenceKey) -> Bool {
        dead.contains(key)
    }

    var runeTargets: [MeleeTarget] = []

    func keyword(editorID: String) -> ReferenceKey? {
        keywords[editorID]
    }

    func runeTriggers(for _: ReferenceKey) -> [MeleeTarget] {
        runeTargets
    }

    func spellHitCandidates() -> [MeleeTarget] {
        runeTargets
    }

    func changeShoutKnowledge(_ change: ShoutKnowledgeChange) {
        switch change {
        case let .addShout(shout): shoutKnowledge.shouts.insert(shout)
        case let .equip(shout):
            shoutKnowledge.equipped = shout
            shoutKnowledge.equippedPower = nil
        case let .equipPower(power):
            shoutKnowledge.equippedPower = power
            shoutKnowledge.equipped = nil
        case let .teachWord(word): shoutKnowledge.knownWords.insert(word)
        case let .unlockWord(word): shoutKnowledge.unlockedWords.insert(word)
        }
    }

    func itemHasKeyword(_ editorID: String, on item: FormID) -> Bool {
        editorID == "ReusableSoulGem" && reusableGems.contains(item)
    }

    func perkModified(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        given bound: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
    ) -> Float {
        perkOwners[entryPoint] = key
        perkSpells[entryPoint] = bound.subjects.forms[.spell]?.key
        return perkValues[entryPoint] ?? value * (perkFactors[entryPoint] ?? 1)
    }

    func raiseSkillFromBook(_ skill: Int32, points: Int) -> Int {
        bookRaises.append((skill: skill, points: points))
        return points
    }

    // MARK: - Later archetypes

    private(set) var commandedBy: [(actor: ReferenceKey, caster: ReferenceKey)] = []
    private(set) var raceChanges: [(actor: ReferenceKey, race: FormID)] = []
    private(set) var eaten: [ReferenceKey] = []
    private(set) var actorHolds: [(actor: ReferenceKey, point: SIMD3<Float>?)] = []
    private(set) var placedHazards: [SIMD3<Float>] = []
    var canChangeRace = true
    var guide = MagicGuidePath.noMarker
    var aimRays: [ReferenceKey: MagicAimRay] = [:]
    var looseBody: ReferenceKey?
    var heldBodies: [ReferenceKey: MagicHeldBody] = [:]
    var living: [ReferenceKey] = []
    private(set) var thrownByPlayer: [ReferenceKey] = []
    private(set) var pushes: [(body: ReferenceKey, impulse: SIMD3<Float>)] = []

    func livingActors(near _: ReferenceKey, radius _: Float) -> [ReferenceKey] {
        living
    }

    func telekinesisTarget(for _: ReferenceKey, within _: Float) -> ReferenceKey? {
        looseBody
    }

    func heldBody(_ key: ReferenceKey) -> MagicHeldBody? {
        heldBodies[key]
    }

    func pushBody(_ key: ReferenceKey, impulse: SIMD3<Float>) {
        pushes.append((body: key, impulse: impulse))
    }

    func markThrownByPlayer(_ key: ReferenceKey) {
        thrownByPlayer.append(key)
    }

    func commandActor(_ actor: ReferenceKey, for caster: ReferenceKey) {
        commandedBy.append((actor: actor, caster: caster))
    }

    func changeRace(of key: ReferenceKey, to race: FormID) -> Bool {
        guard canChangeRace else { return false }
        raceChanges.append((actor: key, race: race))
        return true
    }

    func markEaten(_ key: ReferenceKey) {
        eaten.append(key)
    }

    func placeHazard(
        _: ReferenceKey, at point: SIMD3<Float>, along _: SIMD3<Float>
    ) -> Bool {
        placedHazards.append(point)
        return true
    }
}

extension FakeMagicWorld {
    func aimRay(of key: ReferenceKey) -> MagicAimRay? {
        aimRays[key]
    }

    func holdActor(_ actor: ReferenceKey, at point: SIMD3<Float>?) {
        actorHolds.append((actor: actor, point: point))
    }

    func guidePath(for _: ReferenceKey) -> MagicGuidePath {
        guide
    }

    func forgetPickpocketCatch(of key: ReferenceKey) {
        forgottenCatches.append(key)
    }

    func playerDisguiseChanged(to actor: ReferenceKey?) {
        disguiseChanges.append(actor)
    }

    func noteSpellCast(_ spell: ReferenceKey, by _: ReferenceKey) {
        spellCasts.append(spell)
    }
}
