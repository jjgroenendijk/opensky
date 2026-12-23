// The Papyrus events the engine sends to scripts. Every sender takes its name from here,
// so `openskycli gaps` can list the events scripts handle and the engine never sends.
// A SwiftLint rule rejects an event-name literal elsewhere in the scripting module.

import Foundation
public import OpenSkyFormatsCore

nonisolated public enum PapyrusEngineEvents: Sendable {
    public static let onInit = "OnInit"
    public static let onCellAttach = "OnCellAttach"
    public static let onLoad = "OnLoad"
    public static let onReset = "OnReset"
    public static let onCellLoad = "OnCellLoad"
    public static let onAnimationEvent = "OnAnimationEvent"
    public static let onActivate = "OnActivate"
    public static let onTriggerEnter = "OnTriggerEnter"
    public static let onTriggerLeave = "OnTriggerLeave"
    public static let onUpdate = "OnUpdate"
    public static let onUpdateGameTime = "OnUpdateGameTime"
    public static let onHit = "OnHit"
    public static let onDying = "OnDying"
    public static let onDeath = "OnDeath"
    public static let onRaceSwitchComplete = "OnRaceSwitchComplete"
    public static let onPackageStart = "OnPackageStart"
    public static let onPackageEnd = "OnPackageEnd"
    public static let onPackageChange = "OnPackageChange"
    public static let onBeginState = "OnBeginState"
    public static let onEndState = "OnEndState"
    public static let onUnload = "OnUnload"
    public static let onCellDetach = "OnCellDetach"
    public static let onPlayerLoadGame = "OnPlayerLoadGame"
    public static let onLocationChange = "OnLocationChange"
    public static let onItemAdded = "OnItemAdded"
    public static let onItemRemoved = "OnItemRemoved"
    public static let onObjectEquipped = "OnObjectEquipped"
    public static let onObjectUnequipped = "OnObjectUnequipped"
    public static let onCombatStateChanged = "OnCombatStateChanged"
    public static let onEffectStart = "OnEffectStart"
    public static let onEffectFinish = "OnEffectFinish"
    public static let onMagicEffectApply = "OnMagicEffectApply"
    public static let onTranslationAlmostComplete = "OnTranslationAlmostComplete"
    public static let onTranslationComplete = "OnTranslationComplete"
    public static let onTranslationFailed = "OnTranslationFailed"
    public static let onOpen = "OnOpen"
    public static let onClose = "OnClose"
    public static let onLockStateChanged = "OnLockStateChanged"
    public static let onContainerChanged = "OnContainerChanged"
    public static let onTrigger = "OnTrigger"
    public static let onDestructionStageChanged = "OnDestructionStageChanged"
    public static let onGainLOS = "OnGainLOS"
    public static let onLostLOS = "OnLostLOS"
    public static let onTrackedStatsEvent = "OnTrackedStatsEvent"
    public static let onLycanthropyStateChanged = "OnLycanthropyStateChanged"
    public static let onVampirismStateChanged = "OnVampirismStateChanged"
    public static let onSit = "OnSit"
    public static let onSell = "OnSell"
    public static let onGetUp = "OnGetUp"
    public static let onSpellCast = "OnSpellCast"
    public static let onPlayerFastTravelEnd = "OnPlayerFastTravelEnd"
    public static let onSleepStart = "OnSleepStart"
    public static let onSleepStop = "OnSleepStop"
    public static let onAnimationEventUnregistered = "OnAnimationEventUnregistered"
    public static let onAttachedToCell = "OnAttachedToCell"
    public static let onDetachedFromCell = "OnDetachedFromCell"
    public static let onEquipped = "OnEquipped"
    public static let onUnequipped = "OnUnequipped"
    public static let onRead = "OnRead"
    public static let onEnterBleedout = "OnEnterBleedout"
    public static let onTrapHitStart = "OnTrapHitStart"
    public static let onTrapHit = "OnTrapHit"
    public static let onTrapHitStop = "OnTrapHitStop"
    public static let onGrab = "OnGrab"
    public static let onRelease = "OnRelease"
    public static let onPlayerBowShot = "OnPlayerBowShot"
    public static let onVampireFeed = "OnVampireFeed"
    public static let onWardHit = "OnWardHit"

    /// The event a quest's scripts hear when a story event started it, by event code.
    public static let storyStarts: [FourCC: String] = [
        "KILL": "OnStoryKillActor", "ASSU": "OnStoryAssaultActor",
        "CLOC": "OnStoryChangeLocation", "SCPT": "OnStoryScript", "ADIA": "OnStoryDialogue",
        "AHEL": "OnStoryHello", "AFAV": "OnStoryActivateActor", "AIPL": "OnStoryAddToPlayer",
        "REMP": "OnStoryRemoveFromPlayer", "CRFT": "OnStoryCraftItem",
        "LOCK": "OnStoryPickLock", "INFC": "OnStoryInfection", "CURE": "OnStoryCure",
        "NVPE": "OnStoryNewVoicePower", "DEAD": "OnStoryDiscoverDeadBody",
        "SKIL": "OnStoryIncreaseSkill", "LEVL": "OnStoryIncreaseLevel",
        "CHRR": "OnStoryRelationshipChange", "INTM": "OnStoryIntimidateNPC",
        "BRIB": "OnStoryBribeNPC", "FLAT": "OnStoryFlatterNPC",
        "PRFV": "OnStoryPlayerGetsFavor", "PFIN": "OnStoryPayFine", "JAIL": "OnStoryJail",
        "STIJ": "OnStoryServedTime", "ESJA": "OnStoryEscapeJail", "TRES": "OnStoryTrespass",
        "ADCR": "OnStoryCrimeGold", "ARRT": "OnStoryArrest", "CAST": "OnStoryCastMagic"
    ]

    /// Every event above, lowercased, as Papyrus matches names.
    public static let sent: Set<String> = Set([
        onInit, onCellAttach, onLoad, onCellLoad, onAnimationEvent, onActivate, onTriggerEnter,
        onTriggerLeave, onUpdate, onUpdateGameTime, onHit, onDying, onDeath, onRaceSwitchComplete,
        onPackageStart, onPackageEnd, onPackageChange, onBeginState, onEndState, onUnload,
        onCellDetach, onPlayerLoadGame, onLocationChange, onItemAdded, onItemRemoved,
        onObjectEquipped, onObjectUnequipped, onCombatStateChanged, onEffectStart, onEffectFinish,
        onMagicEffectApply, onTranslationAlmostComplete, onTranslationComplete, onTranslationFailed,
        onOpen, onClose, onLockStateChanged,
        onContainerChanged, onTrigger, onDestructionStageChanged, onGainLOS, onLostLOS,
        onTrackedStatsEvent, onLycanthropyStateChanged, onVampirismStateChanged,
        onSit, onGetUp, onSell, onSpellCast,
        onPlayerFastTravelEnd, onSleepStart, onSleepStop, onReset, onAnimationEventUnregistered,
        onAttachedToCell, onDetachedFromCell, onEquipped, onUnequipped, onRead, onEnterBleedout,
        onTrapHitStart, onTrapHit, onTrapHitStop, onGrab, onRelease, onPlayerBowShot,
        onVampireFeed, onWardHit
    ].map { $0.lowercased() }).union(storyStarts.values.map { $0.lowercased() })
}
