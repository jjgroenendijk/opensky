// The coordinator's per-system state, grouped so each group names its own types.

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface

extension MagicCoordinator {
    /// The game settings the Magic port reads.
    public var holdSettings: MagicHoldSettings {
        rules.holds
    }

    struct CastingState {
        /// The hands pressed last frame, so a press during a shout is refused once.
        var castPressed: Set<SpellHand> = []
        /// Each casting hand as the cues saw it last frame; an idle hand is left out.
        var castingViews: [CastSlot: CastingHandView] = [:]
        /// Each casting hand as the graph event rule saw it last frame.
        var graphHands: [CastSlot: CastingGraphHand] = [:]
        /// Start events raised a step after their cast began, once the graph is casting.
        var pendingStarts: [(slot: CastSlot, event: String)] = []
        /// The last graph event a cast raised, for the readout.
        var lastGraphEvent: String?
        var releaseLatch = SpellReleaseLatch()
        /// NPC hands whose release waits for the spell-fire event.
        var npcReleases: Set<CastSlot> = []
        var npcFired: Set<CastSlot> = []
        /// Seconds each press made while the hands were away has been held. The hand stays
        /// still until the release, or until a spell's cast starts by itself.
        var sheathedPress: [SpellHand: Float] = [:]
        var wasWeaponsDrawn: Bool?
        /// The spell whose art each hand shows now.
        var handArt: [CastSlot: ReferenceKey] = [:]
        /// The enchantments of held staffs and weapons that a hand showed, as spells.
        var itemSpells: [ReferenceKey: ResolvedSpell] = [:]
        /// The casting-slot effects each actor's equip abilities were last matched to.
        var equipSlots: [ReferenceKey: [ReferenceKey]] = [:]
        /// The loaded actors whose outfit enchantments were put on.
        var outfitted: Set<ReferenceKey> = []
        /// The enchantment look each actor's held weapon shows now.
        var weaponEnchantVisuals: [ReferenceKey: [WeaponEnchantVisual]] = [:]
        var placeCheck = CastPlaceCheck()
        var castingCueCount = 0
        var lastCastingCue: String?
        /// An index into the player's known spells. Clamped on read.
        var selection = 0
        var lastCastingAction = CastingActionOutcome.idle
    }

    struct ShoutState {
        var wasShoutHeld = false
        /// Seconds the readout's Shout button still holds the key.
        var panelShoutHold: Float?
        /// The shout the machine is voicing, fixed at the press.
        var voicedShout: ReferenceKey?
        var lastShout = ShoutOutcome.idle
        /// The NPC voice casts in progress, by actor.
        var npcVoices: [ReferenceKey: NPCVoiceCast] = [:]
        /// Seconds left before each NPC's voice is free again.
        var npcRecovery: [ReferenceKey: Float] = [:]
        /// What each NPC's graph said to its voice cast since the last frame.
        var npcNews: [ReferenceKey: VoiceGraphNews] = [:]
        /// The concentration shouts still breathing, the player's too.
        var breaths: [ReferenceKey: VoiceBreath] = [:]
        /// How far the shout of each actor's Shout package is.
        var packageShouts: [ReferenceKey: PackageShout] = [:]
        /// Whom each actor's newest voice cast aims at, when a package started it.
        var packageTargets: [ReferenceKey: ReferenceKey] = [:]
        /// The voice power lines of each actor's last voice cast, the player's too.
        var voiceLines: [ReferenceKey: [VoicePowerLine]] = [:]
        /// Seconds since the player's shout was asked for, until its last line.
        var playerVoiceClock: Float?
        /// Seconds since the player's shout was asked for, until the shout ends.
        var playerShoutAge: Float?
        /// The words of the player's shout after its spell fired, until the shout ends.
        var firedWords: Int?
    }

    struct RuneState {
        /// Runes waiting on the ground, oldest first.
        var runes: [PlacedRune] = []
        var detonatedRunes = 0
        /// How many were ever placed.
        var placedRunes = 0
        /// The runes as last read from or written to the world state.
        var saved = PlacedRunesState()
    }

    struct EnchantingMemory {
        var lastEnchanting = EnchantingOutcome.idle
        var profiles = ItemEnchantmentProfileCache()
    }
}
