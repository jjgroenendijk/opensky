public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
public import OpenSkyProgressionInterface
public import OpenSkyQuestsInterface

/// What the world adapters use of `MagicCoordinator`.
public protocol MagicPort: AnyObject {
    associatedtype FrameStep: MagicFrameStepPort
    var frameStep: FrameStep { get }
    associatedtype ItemUse: MagicItemUsePort
    var itemUse: ItemUse { get }
    associatedtype CarriedSpells: MagicCarriedSpellsPort
    var carriedSpells: CarriedSpells { get }
    associatedtype ScriptCasts: MagicScriptCastsPort
    var scriptCasts: ScriptCasts { get }
    associatedtype WeaponEnchantments: MagicWeaponEnchantmentsPort
    var weaponEnchantments: WeaponEnchantments { get }
    associatedtype ShoutVoice: MagicShoutVoicePort
    var shoutVoice: ShoutVoice { get }
    associatedtype SoulTrapping: MagicSoulTrappingPort
    var soulTrapping: SoulTrapping { get }
    associatedtype NPCSources: MagicNPCSourcesPort
    var npcSources: NPCSources { get }
    associatedtype MenuLines: MagicMenuLinesPort
    var menuLines: MenuLines { get }
    associatedtype Enchanter: MagicEnchanterPort
    var enchanter: Enchanter { get }
    associatedtype MagicMenu: MagicMenuListPort
    var magicMenu: MagicMenu { get }
    associatedtype WorldArchetypeActions: MagicWorldArchetypesPort
    var worldArchetypeActions: WorldArchetypeActions { get }
    associatedtype PlayerHands: MagicPlayerHandsPort
    var playerHands: PlayerHands { get }
    associatedtype ArchetypeActions: MagicArchetypeActionsPort
    var archetypeActions: ArchetypeActions { get }

    associatedtype ActiveEffectRuntime: ActiveEffectRuntimePort
    associatedtype ShoutMachine: ShoutMachinePort
    associatedtype CasterRuntime: CasterRuntimePort
    @discardableResult func applySpellHit(_ hit: SpellHit) -> SpellHitReport
    var caster: CasterRuntime? { get }
    var enchantmentStore: EnchantmentStore? { get }
    var commanded: [CommandedActor] { get }
    /// The runes waiting on the ground.
    var runeMarkers: [RuneMarker] { get }
    /// Sets off each cast rune `touch` meets.
    func touchRunes(_ touch: RuneTouch)
    /// The health `spell` takes from the actor it lands on, before resistance.
    func healthDamage(of spell: SpellPayload) -> Float
    var effects: ActiveEffectRuntime? { get }
    var holdSettings: MagicHoldSettings { get }
    func magicConditionResolution() -> MagicConditionResolution
    var magicLights: [MagicLight] { get }
    func noteEffectsRestored()
    var playerGrabbedReference: ReferenceKey? { get }
    func playerKnownSpells() -> [ResolvedSpell]
    func playerStaff() -> (staff: HeldStaff, charge: EnchantmentCharge)?
    /// The player's casting hands, for the agent's `state player`; nil without a caster.
    func playerCasting() -> PlayerCastingReadout?
    /// The dead actors a spell raised, while they serve.
    var reanimatedActors: Set<ReferenceKey> { get }
    func raceEffectLinks(base: FormID, actor: ReferenceKey) -> [SpellHitEffectLinks]
    var shoutMachine: ShoutMachine { get }
    var shouts: [ReferenceKey: ResolvedShout] { get }
    var summonFades: [ReferenceKey: Float] { get }
    /// The actor plays its arrival clip, so it does not act yet.
    func isArriving(_ actor: ReferenceKey) -> Bool
    func endArrival(of actor: ReferenceKey)

    var timeScales: MagicTimeScales { get }

    func wantsCast(_ hand: SpellHand) -> Bool
    /// Lets an NPC's graph throw the spell in `hand`; it leaves on the spell-fire event.
    @discardableResult func releaseNPCSpell(
        _ hand: SpellHand, by key: ReferenceKey
    ) -> Bool
}

/// The frame step: effects, casting, and the commands they leave.
public protocol MagicFrameStepPort {
    func elapseRestTime(seconds: Double)
    func takeCommands() -> [MagicCommand]
    /// Hears one update of the player's graph, and gives the events its hands answer with,
    /// which the graph takes before its next update.
    func hearPlayerGraph(_ events: [String]) -> [String]
    func advanceCasting(
        _ intent: CastingIntent,
        isPlayerControlled: Bool,
        events: [String],
        weaponsDrawn: Bool?
    ) -> [MagicCommand]
    func advanceEffects(delta: Float) -> [MagicCommand]
}

/// Consuming magic items, authored spells, and dispelling.
public protocol MagicItemUsePort {
    @discardableResult func reconcilePerkAbilities(
        on holder: ActorValueHolder,
        perks: any PerkAccess
    ) -> Bool
    func dispelEffects(on holder: ActorValueHolder, where predicate: (ActiveEffect) -> Bool) -> Int
    @discardableResult func consumeMagicItem(_ item: FormID) -> MagicEffectActionOutcome
    /// Uses up one of the actor's own items, and gives the actor its effects. False when it
    /// has none, or when the item has nothing to eat or drink.
    func feed(_ actor: ReferenceKey, _ item: FormID) -> Bool
    func grantAuthoredSpells(to holder: ActorValueHolder)
    /// The spells `holder` has from its record and from `race`, or from the race of its
    /// record without one.
    func recordSpells(of holder: ActorValueHolder, race: FormID?) -> Set<ReferenceKey>
    /// Gives the player of a new game the spell lists of its record and race.
    func grantPlayerSpells()
    /// Swaps the race's spells, powers, and abilities for those of the new race.
    func changeRace(of holder: ActorValueHolder, from old: FormID, to new: FormID)
    func hasReadiedSpell(in hand: SpellHand) -> Bool
}

/// The effects of the abilities and diseases an actor carries.
public protocol MagicCarriedSpellsPort: CarriedSpellControl {}

/// The spells that scripts cast.
public protocol MagicScriptCastsPort: ScriptedSpellCasting {}

/// Weapon and worn enchantments, and poisons.
public protocol MagicWeaponEnchantmentsPort {
    @discardableResult func applyPlacedPoison(
        _ poison: FormID,
        by caster: ReferenceKey,
        on target: ReferenceKey
    ) -> Int?
    @discardableResult func applyWeaponEnchantment(_ hit: WeaponEnchantmentHit)
        -> WeaponEnchantmentReport?
    func payWeaponEnchantment(_ profile: ItemEnchantmentProfile, by attacker: ReferenceKey) -> Bool
    func applyWeaponPoison(_ hit: WeaponPoisonHit)
    var enchantmentCacheReadout: EnchantmentCacheReadout { get }
    func enchantmentLine(of item: FormID, on holder: ActorValueHolder?) -> String?
    func enchantmentProfile(of item: FormID, on holder: InventoryHolder?) -> ItemEnchantmentProfile?
    @discardableResult func equipmentChanged(on holder: InventoryHolder) -> WornEnchantmentReport
    func chargePercent(of item: FormID) -> Float?
    func refusesWornEnchantment(of item: FormID, on holder: InventoryHolder) -> Bool
    func rechargeOffer(for item: FormID) -> RechargeOffer?
    @discardableResult func recharge(_ item: FormID, gemIndex: Int) -> Bool
}

/// Shouts the player and NPCs voice.
public protocol MagicShoutVoicePort {
    @discardableResult func npcShout(_ spell: ReferenceKey, by holder: ActorValueHolder) -> Bool
    /// How long a fighter counts on from the start of the shout with the word spell `spell`
    /// until the spell leaves.
    func npcReleaseSeconds(of spell: ReferenceKey) -> Float
    /// Starts the shout of a Shout package. False when the voice cannot start.
    func startPackageShout(
        _ spell: ReferenceKey, at target: ReferenceKey, by holder: ActorValueHolder,
        justHeadtracks: Bool
    ) -> Bool
    /// Whom the shout or the breath that a package started aims at. Nil for any other voice
    /// cast.
    func packageShoutTarget(of actor: ReferenceKey) -> ReferenceKey?
    /// How far the package's shout is. Nil when none runs, so the package starts one.
    func packageShout(of actor: ReferenceKey) -> PackageShoutProgress?
    /// The body has no way to perform the release, so the shout ends without its spell.
    func voiceReleaseFailed(of actor: ReferenceKey)
    func npcShouts(of holder: ActorValueHolder) -> [ResolvedShout]
    func restoreShoutCooldown(_ seconds: Float, of total: Float)
    func advanceShout(
        held: Bool,
        delta: Float,
        events: [String],
        isPlayerControlled: Bool
    ) -> [MagicCommand]
    /// Ends a breath, or takes the spell of a shout that has not fired. False when there was
    /// neither.
    @discardableResult func interruptVoice(of actor: ReferenceKey) -> Bool
    /// One frame of every NPC voice cast: its lines, its spell, and its recovery.
    /// `isShouting` reads the actor graph's `IsShouting`, nil when it has none.
    func advanceNPCShouts(
        delta: Float, isShouting: (ReferenceKey) -> Bool?
    ) -> [MagicCommand]
    /// An NPC graph fired `event`, which may start, fire, or break off its voice cast.
    func hearNPCGraphEvent(_ event: String, from actor: ReferenceKey)
    /// The voice cast `actor` runs now, or nil.
    func npcVoiceCast(of actor: ReferenceKey) -> NPCVoiceCastReadout?
    /// Every concentration shout that breathes now, the player's too.
    var breathingVoices: [BreathingVoice] { get }
}

/// What an NPC could cast or drink in a fight.
public protocol MagicNPCSourcesPort {
    /// Its spells, scrolls, staffs, shouts, and potions. `heldOnly` leaves out everything that
    /// is in no hand.
    func sources(of holder: ActorValueHolder, heldOnly: Bool) -> [NPCMagicSource]
    /// `item` as a staff that `holder` could use, carried or not. Nil for anything else.
    func staff(_ item: FormID, for holder: ActorValueHolder) -> NPCMagicSource?
    /// The weapon that a Bound Weapon effect makes, as a load-order form ID.
    func boundWeapon(of effect: ResolvedSpellEffect) -> FormID?
    func staffCharges(of holder: ActorValueHolder) -> [SpellHand: Float]
    /// Whether an effect of `spell` runs on `holder`.
    func isRunning(_ spell: ReferenceKey, on holder: ActorValueHolder) -> Bool
    /// Whether the magic effect's own conditions pass on `holder`, cast by `caster`.
    func holds(
        _ effect: ResolvedSpellEffect, on holder: ActorValueHolder, by caster: ReferenceKey
    ) -> Bool
    func holds(_ conditions: ConditionList, subject: ReferenceKey?, target: ReferenceKey?) -> Bool
}

/// Deaths and the souls they fill gems with.
public protocol MagicSoulTrappingPort {
    @discardableResult func noteDeath(
        of victim: ReferenceKey,
        killer: ReferenceKey?,
        weapon: FormID?
    ) -> SoulTrapOutcome?
    @discardableResult func trapSoul(
        of victim: ReferenceKey,
        by caster: ReferenceKey
    ) -> SoulTrapOutcome
}

/// The arcane enchanter's menu.
public protocol MagicEnchanterPort {
    var enchanterChoices: EnchanterChoices { get }
    func disenchant(_ item: FormID) -> EnchanterAnswer
    func refusal(of selection: EnchanterSelection) -> String?
    func enchant(_ selection: EnchanterSelection) -> EnchanterAnswer
    /// The magnitude slider for `selection`, or nil when it has one step or fewer.
    func slider(of selection: EnchanterSelection) -> EnchanterSlider?
    /// What `selection` makes so far, for the menu's card.
    func preview(of selection: EnchanterSelection) -> EnchanterPreview
}

/// The lines a menu shows for a read book or a readied spell.
public protocol MagicMenuLinesPort {
    /// Reads `item` and gives the line the outcome shows, or nil for no spell tome.
    func readBookLine(_ item: FormID) -> String?
    /// Uses the spell tome `item` of `holder`, which loses it when the spell is new. Gives the
    /// line to show, empty for a new spell; nil for no spell tome.
    func readTomeLine(_ item: FormID, from holder: InventoryHolder) -> String?
    /// Readies a known spell or takes it off, and gives the line the outcome shows.
    func useKnownSpellLine(at index: Int, _ press: HandPress) -> String
}

/// What the Magic menu lists.
public protocol MagicMenuListPort {
    /// The text of each magic "Favorite" stat the player has a use for, by stat name.
    func favoriteTexts(_ stats: MiscStatsState) -> [String: String]
    var isPlayerTakingHealthDamage: Bool { get }
    var magicMenuSpells: [MagicMenuSpell] { get }
    /// The tab titles in the menu's order.
    var magicMenuCategoryOrder: [String] { get }
    var magicMenuActiveEffects: [MagicMenuSpell] { get }
    var magicMenuActiveEffectsTitle: String { get }
    var magicMenuShouts: [MagicMenuSpell] { get }
    func readyShout(at index: Int, texts: GameSettingTexts<ShoutMenuText>) -> String
    func shoutUnlockStep(at index: Int, texts: GameSettingTexts<ShoutMenuText>) -> ShoutUnlockStep?
    func unlockShout(at index: Int) -> ShoutUnlockReply
}

/// The player's hands, and what they hold.
public protocol MagicPlayerHandsPort {
    /// What `press` does with a carried item; nil for an item that takes no hand.
    func action(for item: FormID, _ press: HandPress) -> HandAction?
    /// Readies a scroll or puts it away, and gives the line to show. Nil for another item.
    func useScroll(_ item: FormID, _ action: HandAction) -> String?
    var readiedScrolls: Set<FormID> { get }
    /// Takes everything out of `hands`.
    func clear(_ hands: HandSlots)
}

/// Effects that act on the world when a spell or a weapon lands.
public protocol MagicWorldArchetypesPort {
    @discardableResult func applyWeaponEnhancement(
        attacker: ReferenceKey,
        target: ReferenceKey
    ) -> Int
    func spellLanded(_ payload: SpellPayload, at point: SIMD3<Float>)
}

/// What the running effects do to an actor.
public protocol MagicArchetypeActionsPort {
    func cloakIsRunning(on holder: ActorValueHolder) -> Bool?
    /// Ward Power over the strongest running ward's magnitude; 0 with no ward.
    func castStrength(on holder: ActorValueHolder) -> Float
    func influence(of key: ReferenceKey) -> ActorMagicInfluence
    /// Whether a running Grab Actor holds `key`.
    func isGrabbed(_ key: ReferenceKey) -> Bool
    /// Whether that Grab Actor holds `key` on its feet, because nothing knocks it down.
    func isHeldUpright(_ key: ReferenceKey) -> Bool
    /// Whether an Invisibility effect runs on `key`.
    /// The sequences of `key`'s Invisibility effects; false while conditions hold one back.
    func invisibilityEffects(on key: ReferenceKey) -> [UInt64: Bool]
    /// Ends `key`'s Invisibility and Etherealize, because it acted. Returns how many ended.
    @discardableResult func breakConcealment(of key: ReferenceKey) -> Int
    /// Ends every Calm effect on an attacked actor.
    @discardableResult func endCalm(of key: ReferenceKey) -> Int
}

/// The default arguments a protocol requirement cannot carry.
extension MagicWeaponEnchantmentsPort {
    @discardableResult public func enchantmentProfile(of item: FormID) -> ItemEnchantmentProfile? {
        enchantmentProfile(of: item, on: nil)
    }
}
