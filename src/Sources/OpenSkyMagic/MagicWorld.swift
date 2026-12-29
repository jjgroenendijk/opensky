// The world side of the magic domain: what `MagicCoordinator` reads from the
// running session. The app answers it; a test passes a fake.
// See docs/opensky/core/coordinators.md.

import OpenSkyActorsInterface
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
public import OpenSkyPhysics
public import OpenSkyProgressionInterface
import simd

/// What `MagicCoordinator` reads from the running world. Skill uses pass
/// through to the session's skill runtime.
@MainActor
public protocol MagicWorld: AnyObject, SkillUseReporting, MagicArchetypeWorld,
    ScriptedCastWorld, SummonWorld
{
    /// `GameClock.daysPassed`. Zero without a renderer.
    var gameDaysPassed: Float { get }
    /// The current value of the global named `editorID`; nil when there is none.
    func globalValue(editorID: String) -> Float?
    /// Every inventory. Nil without an item runtime.
    var inventory: (any InventoryAccess)? { get }
    /// Every actor's equipment. Nil without an item runtime.
    var equipment: (any EquipmentAccess)? { get }

    /// Nil when `key` is not the player and not a resident actor.
    func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder?
    /// The player and every resident actor: the set effects tick on.
    func regeneratingHolders() -> [ActorValueHolder]
    /// The resident actor nearest the camera, for the effects readout.
    func nearestActorValueHolder() -> ActorValueHolder?
    /// Every resident actor other than the player, in a stable order.
    func residentActorKeys() -> [ReferenceKey]
    func actorName(_ holder: ActorValueHolder) -> String
    /// The name the game shows for `holder`, or nil for an actor without one.
    func displayName(of holder: ActorValueHolder) -> String?
    func itemName(_ item: FormID) -> String
    /// The name of the best copy the player carries.
    func carriedName(_ item: FormID) -> String

    /// Launches a spell projectile. False when the session cannot fly one.
    @discardableResult
    func fireSpellProjectile(_ payload: SpellPayload) -> Bool
    /// Whether `payload` keeps a flame projectile alive while it is cast.
    func launchesFlame(_ payload: SpellPayload) -> Bool
    /// The effects of `payload` whose own explosion is a chain explosion.
    func chainEffects(of payload: SpellPayload) -> Set<FormID>

    /// How often the projectile of a held aimed spell launches again, or nil without one.
    func relaunchInterval(of payload: SpellPayload) -> Float?
    /// What `caster`'s aim ray reaches, out to `range`.
    func aimedSpellTarget(within range: Float, for caster: ReferenceKey) -> SpellAim
    /// What a ray from the hand that casts `payload` reaches.
    func handAim(within range: Float, of payload: SpellPayload) -> SpellAim
    /// The actor under the player's crosshair, else what that ray reaches.
    func targetActorAim(within range: Float, of payload: SpellPayload) -> SpellAim
    /// The actor in front of `caster` that a touch spell lands on.
    func touchTarget(of caster: ReferenceKey) -> ReferenceKey?
    /// Where a target-location cast lands: a hit actor gives its feet.
    func aimedLocationTarget(within range: Float, of payload: SpellPayload) -> SpellAim
    /// The load-order `SNDR` of a failed cast: `MFSN`, or `SFSN` for a shout.
    func castFailSound(shout: Bool) -> FormID?
    /// Living actors hostile to `key` within `radius` world units of it.
    func cloakTargets(around key: ReferenceKey, radius: Float) -> [ReferenceKey]
    /// Pushes `targets` away from `source` by the impact force of `payload`'s `PROJ`,
    /// as a cloak's spell lands on them. Shield Charge knocks enemies down this way.
    func knock(_ targets: [ReferenceKey], awayFrom source: ReferenceKey, by payload: SpellPayload)
    /// Whether `holder`'s base record or race carries the keyword `editorID`.
    func actorHasKeyword(_ editorID: String, on holder: ActorValueHolder) -> Bool
    /// Whether `item`'s base record carries the keyword named `editorID`.
    func itemHasKeyword(_ editorID: String, on item: FormID) -> Bool
    /// One condition function's value as a readout word. The registry lives
    /// above this module, so the app runs the probe.
    func conditionText(of function: UInt16, parameter: UInt32, in context: ConditionContext)
        -> String
    /// What `key`'s perks make of `value`, with `subjects` bound and `seams` laid over
    /// the live conditions.
    func perkModified(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        given conditions: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
    ) -> Float
    /// Raises the player's skill at actor value index `skill` by `points` levels, for
    /// a read skill book. Returns how many levels it rose.
    @discardableResult
    func raiseSkillFromBook(_ skill: Int32, points: Int) -> Int
    /// The player ate `item`, an ingredient, which teaches its first effect.
    func playerAteIngredient(_ item: FormID)
    /// Whether a hostile effect of `caster` works on `target`.
    func caster(_ caster: ReferenceKey, mayHarm target: ReferenceKey) -> Bool
    /// The difficulty's factor on the health that magic takes from `victim`.
    func healthLossFactor(of victim: ReferenceKey) -> Float
    /// A ghost, on which no spell works.
    func refusesMagic(_ key: ReferenceKey) -> Bool
    /// Whether `target` faces `source` within a ward's front arc.
    func actor(_ target: ReferenceKey, faces source: ReferenceKey) -> Bool
    /// Whether no placed geometry stands between `point` and `target`.
    func point(_ point: SIMD3<Float>, canSee target: ReferenceKey) -> Bool
    /// Shows `text` in the HUD's notification line.
    func postNotification(_ text: String)
    /// Announces a spell a tome taught, in the HUD's big notice.
    func announceSpellLearned(_ name: String)
    /// Whether `base`'s worn restriction list names one of `item`'s keywords.
    func enchantment(_ base: ResolvedEnchantment, fits item: FormID) -> Bool
    /// The player's shouts and words, from the script state the natives write.
    var shoutKnowledge: ShoutKnowledge { get }
    func changeShoutKnowledge(_ change: ShoutKnowledgeChange)
    /// The `KYWD` named `editorID` in the load order.
    func keyword(editorID: String) -> ReferenceKey?
    /// The living actors that set off a rune of `caster`: its enemies and those neutral to it.
    func runeTriggers(for caster: ReferenceKey) -> [MeleeTarget]
    /// Every actor a spell landing in the world can reach.
    func spellHitCandidates() -> [MeleeTarget]
    /// The sizes the payload's `PROJ` and its explosion give a rune.
    func runeBody(of payload: SpellPayload) -> RuneBody
    /// The loaded cell `position` lies in.
    func runeCell(at position: SIMD3<Float>) -> CellSceneLocation?
    func isCellLoaded(_ cell: CellSceneLocation) -> Bool
    func isGhost(_ actor: ReferenceKey) -> Bool
    /// The nearest navmesh point within `radius` of `point`; nil with none in reach.
    func navmeshPoint(near point: SIMD3<Float>, within radius: Float) -> SIMD3<Float>?
    /// The player stands in an exterior cell, where runes reach farther.
    var isOutdoors: Bool { get }
    /// `key`'s passing effects at an entry point that picks a spell, highest priority first.
    func perkChoices(
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        subjects: PerkEvaluationSubjects,
        seams: ConditionContext
    ) -> [PerkEntryPointChoice]
    func isActorDead(_ key: ReferenceKey) -> Bool
    /// The race the player has now; nil in a session that does not know it.
    var playerRace: FormID? { get }
    /// The spells the quest aliases `key` fills give it.
    func aliasSpells(of key: ReferenceKey) -> Set<ReferenceKey>
    /// Every cast, for the Papyrus `OnSpellCast` event.
    func noteSpellCast(_ spell: ReferenceKey, by caster: ReferenceKey)
    /// The actor rides a dragon in the air (`IsOnFlyingMount`).
    func isOnFlyingMount(_ key: ReferenceKey) -> Bool
    /// The actor no longer refuses a pickpocket for having caught the player.
    func forgetPickpocketCatch(of key: ReferenceKey)
    /// Raises `OnHit` for one entry that reached an actor.
    func reportEffectHit(_ hit: EffectHitNote)
    /// The player's disguise is now `actor`, or ended with nil.
    func playerDisguiseChanged(to actor: ReferenceKey?)
    /// Whether `key` holds its weapons out, which shows a weapon enchantment.
    func weaponsDrawn(of key: ReferenceKey) -> Bool
}

extension MagicWorld {
    public func chainEffects(of _: SpellPayload) -> Set<FormID> {
        []
    }

    public func handAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        aimedSpellTarget(within: range, for: payload.caster)
    }

    public func targetActorAim(within range: Float, of payload: SpellPayload) -> SpellAim {
        handAim(within: range, of: payload)
    }

    public func touchTarget(of _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    public func aimedLocationTarget(within range: Float, of payload: SpellPayload) -> SpellAim {
        handAim(within: range, of: payload)
    }

    /// A session with no scripts tells nobody.
    public func reportEffectHit(_: EffectHitNote) {}

    /// A session with no pickpocketing has no catch to forget.
    public func forgetPickpocketCatch(of _: ReferenceKey) {}

    public var playerRace: FormID? {
        nil
    }

    public func aliasSpells(of _: ReferenceKey) -> Set<ReferenceKey> {
        []
    }

    /// A session with no mounts has no rider in the air.
    public func isOnFlyingMount(_: ReferenceKey) -> Bool {
        false
    }

    /// A session with no perks leaves every value as authored.
    public func perkModified(
        _ value: Float,
        at _: PerkEntryPoint,
        on _: ReferenceKey,
        given _: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
    ) -> Float {
        value
    }

    /// `key`'s perks applied to `value`, under `subjects` and, unless given, empty seams.
    func perkModified(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        subjects: PerkEvaluationSubjects,
        seams: ConditionContext = ConditionContext()
    ) -> Float {
        perkModified(value, at: entryPoint, on: key, given: (subjects, seams))
    }

    /// A session with no progression raises nothing.
    @discardableResult
    public func raiseSkillFromBook(_: Int32, points _: Int) -> Int {
        0
    }

    /// A session with no alchemy learns nothing.
    public func playerAteIngredient(_: FormID) {}

    /// A session with no scripts hears no cast.
    public func noteSpellCast(_: ReferenceKey, by _: ReferenceKey) {}

    public func postNotification(_: String) {}

    /// A session with no actor records names nobody.
    public func displayName(of _: ActorValueHolder) -> String? {
        nil
    }

    public func announceSpellLearned(_: String) {}

    /// A session with no keyword index finds none.
    public func itemHasKeyword(_: String, on _: FormID) -> Bool {
        false
    }

    /// A session with no placement treats every actor as facing every source.
    public func actor(_: ReferenceKey, faces _: ReferenceKey) -> Bool {
        true
    }

    /// A session with no form lists restricts nothing.
    public func enchantment(_: ResolvedEnchantment, fits _: FormID) -> Bool {
        true
    }

    /// A session with no scripts knows no shout.
    public var shoutKnowledge: ShoutKnowledge {
        ShoutKnowledge()
    }

    public func changeShoutKnowledge(_: ShoutKnowledgeChange) {}

    /// A session with no keyword index finds none, so no spell is a rune.
    public func keyword(editorID _: String) -> ReferenceKey? {
        nil
    }

    public func runeTriggers(for _: ReferenceKey) -> [MeleeTarget] {
        []
    }

    public func spellHitCandidates() -> [MeleeTarget] {
        []
    }

    public func runeBody(of _: SpellPayload) -> RuneBody {
        .none
    }

    public func runeCell(at _: SIMD3<Float>) -> CellSceneLocation? {
        nil
    }

    public func isCellLoaded(_: CellSceneLocation) -> Bool {
        true
    }

    public func isGhost(_: ReferenceKey) -> Bool {
        false
    }

    public func navmeshPoint(near _: SIMD3<Float>, within _: Float) -> SIMD3<Float>? {
        nil
    }

    /// A session with no physics pushes nobody.
    public func knock(_: [ReferenceKey], awayFrom _: ReferenceKey, by _: SpellPayload) {}

    public var isOutdoors: Bool {
        false
    }

    public func perkChoices(
        at _: PerkEntryPoint,
        on _: ReferenceKey,
        subjects _: PerkEvaluationSubjects,
        seams _: ConditionContext
    ) -> [PerkEntryPointChoice] {
        []
    }

    /// A session with no world places no actor.
    public func isActorDead(_: ReferenceKey) -> Bool {
        false
    }

    /// A session with no collision has no walls.
    public func point(_: SIMD3<Float>, canSee _: ReferenceKey) -> Bool {
        true
    }
}
