// The world side of the inventory domain: what `InventoryCoordinator` reads
// from the running session. The app answers it; a test passes a fake. Changes
// to the world go back to the app as `InventoryCommand` values.
// See docs/opensky/core/coordinators.md.

public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
public import OpenSkyProgressionInterface
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What `InventoryCoordinator` reads from the running world. Reference lookups
/// go through the item runtime's `references` instead.
@MainActor
public protocol InventoryWorld: AnyObject {
    /// The interaction under the crosshair, which every item action acts on.
    var crosshairInteraction: PlacedInteraction? { get }
    /// Where the player's drop of `item` lands; nil `item` asks only whether one can. Nil
    /// when no cell is resident, because an object needs a cell to exist in.
    func dropPlacement(of item: FormID?) -> DropPlacement?
    /// Where a drop by `holder` lands, loaded or not. Nil for a holder with no known place.
    func holderDropPlacement(of holder: ReferenceKey) -> DropPlacement?
    /// The resident ACHR nearest the camera.
    func nearestActorEntry() -> RuntimeReferenceEntry?
    /// What the actor's cell build could not draw, tagged by its ACHR FormID.
    func appearanceSkipReasons(forActor reference: FormID) -> [String]
    /// The bounty taking one `item` from `reference` would accrue. Zero
    /// without a crime runtime.
    func theftBounty(of item: FormID, from reference: ReferenceKey) -> Int32
    /// The enchantment `item` carries, as worn by `owner`.
    func enchantmentLine(of item: FormID, on owner: ReferenceKey) -> String?
    /// Whether `holder` cannot put on `item` beside the bound weapon enchantment it wears.
    func refusesWornEnchantment(of item: FormID, on holder: InventoryHolder) -> Bool
    /// The names in `ArmourWarmth.keywords` that `item` has; nil outside survival mode.
    func warmthKeywords(of item: FormID) -> Set<String>?
    var enchantmentCacheReadout: EnchantmentCacheReadout { get }
    /// Game days passed, which a harvest records. Nil without a clock.
    var gameDaysPassed: Float? { get }
    /// The Tamriel month, 1 to 12, which picks a harvest's season. Nil without a clock.
    var gameMonth: Int? { get }
    /// The name of the skill `index` in the player's language.
    func skillName(at index: Int32) -> String
    /// The player's current Speech skill. Nil without actor values.
    func playerSpeechSkill() -> Float?
    /// `key`'s current Pickpocket skill. Nil without actor values.
    func pickpocketSkill(of key: ReferenceKey) -> Float?
    /// `key`'s current value of the actor value `index`. Nil without actor values.
    func actorValue(_ index: Int32, of key: ReferenceKey) -> Float?
    /// Whether `key` carries the teammate mark of `SetPlayerTeammate`.
    func isPlayerTeammate(_ key: ReferenceKey) -> Bool
    /// Whether the actor `key` had its 3D in the world before its cell unloaded.
    func hadBody(_ key: ReferenceKey) -> Bool
    /// Whether the actor `key` has died.
    func isDead(_ key: ReferenceKey) -> Bool
    /// Whether the actor `key` is in combat.
    func isFighting(_ key: ReferenceKey) -> Bool
    /// Whether the actor's package keeps it from picking a weapon as it dresses
    /// (docs/skyrim/formats/packages.md#weapon-flags).
    func leavesWeaponsOut(_ key: ReferenceKey) -> Bool
    /// `key`'s current `CarryWeight`. Nil without actor values.
    func carryWeight(of key: ReferenceKey) -> Float?
    /// The game day `key` last caught the player pickpocketing, kept in the save.
    func pickpocketCaughtDay(of key: ReferenceKey) -> Float?
    /// Records a catch on `day`, with the crime faction it was charged to.
    func notePickpocketCatch(on day: Float?, chargedTo faction: ReferenceKey?, by key: ReferenceKey)
    /// Whether `observer` has detected the player right now.
    func detectsPlayer(_ observer: ReferenceKey) -> Bool
    /// `observer` detects the player outright from now on.
    func revealPlayer(to observer: ReferenceKey)
    /// Lands the poison `poison` on `target`, from the player. False when nothing landed.
    func applyPlacedPoison(_ poison: FormID, on target: ReferenceKey) -> Bool
    /// `effect`'s name in the load order's language.
    func magicEffectName(_ effect: ResolvedMagicEffect) -> String
    /// The text a passing Set Activate Label perk of the player puts on `reference`'s
    /// prompt, such as a werewolf's "Feed". Nil keeps the authored label.
    func perkActivateLabel(for reference: FormID) -> String?
    /// Plays the `SNDR` `sound` at `position`, such as an item's pickup sound.
    func playItemSound(_ sound: FormID, at position: SIMD3<Float>)
    /// Tells the scripts of `item` that the player sold it.
    func noteItemSold(_ item: FormID)
    /// Whether `base` is a `BOOK`, which the crosshair offers to read.
    func isBook(_ base: FormID) -> Bool
    /// The NPC a show-owner container (`CONT` flag 0x04) names in its prompt, or nil.
    func shownOwner(of interaction: PlacedInteraction) -> String?
    /// The name a quest alias gave the target, or nil to show its own name.
    func questDisplayName(of interaction: PlacedInteraction) -> String?
    /// The name an alias gave a carried copy, over the item's own name.
    func questName(_ text: ItemQuestText, baseName: String) -> String?
    /// Bases of the items a running quest holds in a Quest Object alias. A quest that holds
    /// `target` in such an alias is left out.
    func questItemBases(exceptOfQuestsHolding target: ReferenceKey?) -> Set<FormID>
    /// True during a real jail stay, which hides the player's quest items.
    var hidesQuestItems: Bool { get }
    var isPlayerSneaking: Bool { get }
    /// What `key`'s perks make of `value`, with `subjects` bound and `seams` laid over
    /// the live conditions.
    func perkModified(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        given conditions: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
    ) -> Float
}

extension InventoryWorld {
    public func skillName(at index: Int32) -> String {
        ActorValueIdentity.name(at: index) ?? ""
    }

    public func pickpocketSkill(of _: ReferenceKey) -> Float? {
        nil
    }

    public func isPlayerTeammate(_: ReferenceKey) -> Bool {
        false
    }

    public func hadBody(_: ReferenceKey) -> Bool {
        true
    }

    public func isDead(_: ReferenceKey) -> Bool {
        false
    }

    public func isFighting(_: ReferenceKey) -> Bool {
        false
    }

    public func leavesWeaponsOut(_: ReferenceKey) -> Bool {
        false
    }

    public func carryWeight(of _: ReferenceKey) -> Float? {
        nil
    }

    public func pickpocketCaughtDay(of _: ReferenceKey) -> Float? {
        nil
    }

    public func notePickpocketCatch(on _: Float?, chargedTo _: ReferenceKey?, by _: ReferenceKey) {}

    public func detectsPlayer(_: ReferenceKey) -> Bool {
        false
    }

    public func revealPlayer(to _: ReferenceKey) {}

    public func applyPlacedPoison(_: FormID, on _: ReferenceKey) -> Bool {
        false
    }

    public var gameMonth: Int? {
        nil
    }

    public func magicEffectName(_ effect: ResolvedMagicEffect) -> String {
        effect.displayName
    }

    /// A session with no actor values trades at the starting Speech skill.
    public func playerSpeechSkill() -> Float? {
        nil
    }

    public func perkActivateLabel(for _: FormID) -> String? {
        nil
    }

    public func isBook(_: FormID) -> Bool {
        false
    }

    public func shownOwner(of _: PlacedInteraction) -> String? {
        nil
    }

    public func questDisplayName(of _: PlacedInteraction) -> String? {
        nil
    }

    public func questItemBases(exceptOfQuestsHolding _: ReferenceKey?) -> Set<FormID> {
        []
    }

    public var isPlayerSneaking: Bool {
        false
    }

    /// A session with no perks leaves every value as it is.
    public func perkModified(
        _ value: Float,
        at _: PerkEntryPoint,
        on _: ReferenceKey,
        given _: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
    ) -> Float {
        value
    }

    /// `key`'s perks applied to `value`, under `subjects` and, unless given, empty seams.
    public func perkModified(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        subjects: PerkEvaluationSubjects,
        seams: ConditionContext = ConditionContext()
    ) -> Float {
        perkModified(value, at: entryPoint, on: key, given: (subjects, seams))
    }
}
