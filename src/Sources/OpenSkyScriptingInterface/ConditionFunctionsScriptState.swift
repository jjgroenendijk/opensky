// Condition functions that read what a script set with a native, such as `SetGhost` or
// `SetKeywordData`. The scripting module fills the snapshot on the main actor.
// See docs/opensky/scripting/condition-functions.md#script-state.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData

/// The script state of every form a script changed, keyed by that form.
nonisolated public struct ScriptedStateConditionResolution: ConditionResolution, Sendable {
    public static let empty = ScriptedStateConditionResolution(states: nil)

    private let states: [ReferenceKey: ScriptedReferenceState]?
    /// The shout each resident actor has ready, the record's one included.
    private let equippedShouts: [ReferenceKey: ReferenceKey]

    public init(
        states: [ReferenceKey: ScriptedReferenceState]?,
        equippedShouts: [ReferenceKey: ReferenceKey] = [:]
    ) {
        self.states = states
        self.equippedShouts = equippedShouts
    }

    /// A script's `EquipShout` first, then what the actor readied when the state was built.
    func equippedShout(of key: ReferenceKey) -> ReferenceKey? {
        state(of: key)?.form(ScriptedStateName.equippedShout) ?? equippedShouts[key]
    }

    /// The state of `key`, empty when no script changed it. Nil when nothing was wired.
    func state(of key: ReferenceKey) -> ScriptedReferenceState? {
        guard let states else { return nil }
        return states[key] ?? ScriptedReferenceState()
    }
}

nonisolated extension ConditionContext {
    public var scriptedState: ScriptedStateConditionResolution {
        _read { yield self[resolution: ScriptedStateConditionResolution.self] }
        set { self[resolution: ScriptedStateConditionResolution.self] = newValue }
    }
}

/// The names natives store flags and values under, shared with the conditions.
nonisolated public enum ScriptedStateName: Sendable {
    public static let ghost = "ghost"
    public static let unconscious = "unconscious"
    public static let restrained = "restrained"
    public static let playerTeammate = "playerTeammate"
    /// `Actor.SetAttackActorOnSight`.
    public static let attackedOnSight = "attackActorOnSight"
    /// `ObjectReference.BlockActivation`.
    public static let activationBlocked = "activationBlocked"
    public static let allowFlying = "allowFlying"
    /// The form `Actor.SetForcedLandingMarker` stores.
    public static let forcedLandingMarker = "forcedLandingMarker"
    /// `Actor.SetHeadTracking`, and the form `Actor.SetLookAt` stores.
    public static let headTracking = "headTracking"
    public static let lookAt = "lookAt"
    /// The target of `Actor.SetLookAt` with pathing, which turns the body.
    public static let bodyLookAt = "bodyLookAt"
    /// `Actor.AllowPCDialogue`.
    public static let pcDialogue = "pcDialogue"
    /// `Actor.AllowBleedoutDialogue`.
    public static let bleedoutDialogue = "bleedoutDialogue"
    public static let flyingMountLandingRefused = "flyingMountLandingRefused"
    public static let alerted = "alerted"
    /// The value `Actor.SetAlpha` stores, and whether it asked for a fade.
    public static let alpha = "SetAlpha"
    public static let alphaFades = "alphaFades"
    /// The last date of the bribed or intimidated mark, as one number.
    public static let dealLastDate = "dealLastDate"
    /// The caster that commands a summoned or raised actor, and the effect that holds it: the
    /// actor it runs on, and the two halves of its sequence.
    public static let commander = "commander"
    public static let commandHolder = "commandHolder"
    public static let commandEffectLow = "commandEffectLow"
    public static let commandEffectHigh = "commandEffectHigh"
    public static let commandRaised = "commandRaised"
    public static let cleared = "cleared"
    /// Stays set once a location was cleared, also after it stops being cleared.
    public static let everCleared = "everCleared"
    /// On an interior cell: `Cell.SetPublic` made it public.
    public static let publicCell = "public"
    /// On an interior cell: its owner unlocked a door into it, so the player may enter.
    public static let openedByOwner = "openedByOwner"
    /// The owner warned the strangers in the cell before it locks the doors.
    public static let warnedToLeave = "warnedToLeave"
    /// On a dead actor: the pile `Actor.AttachAshPile` gave it. The actor is then no usable
    /// corpse (docs/skyrim/scripting/papyrus-activation.md).
    public static let ashPile = "ashPile"
    public static let essential = "essential"
    public static let protected = "protected"
    /// On an actor, as its cell unloads: its body was in the world, and the essential and
    /// protected marks it keeps
    /// (docs/skyrim/scripting/condition-functions-unloaded.md#what-the-actor-is).
    public static let hadBody = "hadBody"
    public static let essentialMark = "essentialMark"
    public static let protectedMark = "protectedMark"
    /// On an actor: `UnequipShout` took off the shout its record readies.
    public static let shoutUnequipped = "shoutUnequipped"
    /// On an actor: `EnableAI(false)` stopped its AI.
    public static let aiDisabled = "aiDisabled"
    /// On the actor's base: `ActorBase.SetInvulnerable`.
    public static let invulnerable = "invulnerable"
    /// On an actor: `Actor.SetNotShowOnStealthMeter`.
    public static let notShowOnStealthMeter = "notShowOnStealthMeter"
    /// The faction `Actor.SetCrimeFaction` set, and the mark that the record's `CRIF` no
    /// longer answers, which a later faction does not take away.
    public static let crimeFaction = "crimeFaction"
    public static let noCrimeFaction = "noCrimeFaction"
    /// On a faction, the marks it keeps about the player: `SetPlayerExpelled`, a murdered
    /// or attacked member, and an enemy since the game day in `playerEnemyDay`.
    public static let playerExpelled = "playerExpelled"
    public static let playerMurder = "playerMurder"
    public static let playerAttack = "playerAttack"
    public static let playerEnemy = "playerEnemy"
    public static let playerEnemyDay = "playerEnemyDay"
    public static let equippedShout = "equippedShout"
    /// On an actor: the power in the voice slot, which it shares with the shout.
    public static let equippedPower = "equippedPower"
    public static let doingFavor = "doingFavor"
    public static let talkedToPlayer = "talkedToPlayer"
    public static let eaten = "eaten"
    /// On the player: `Game.SetBeastForm(true)` until `SetBeastForm(false)`.
    public static let beastForm = "beastForm"
    /// An actor kneeling at zero health instead of dying.
    public static let bleedingOut = "bleedingOut"
    /// `Actor.SetNoBleedoutRecovery(true)` keeps a kneeling actor down.
    public static let noBleedoutRecovery = "noBleedoutRecovery"
    /// `Actor.StartDeferredKill` holds the actor's death until `EndDeferredKill`.
    public static let deferredKill = "deferredKill"
    /// The value `Actor.SetCriticalStage` stores: goo or ash, started or ended; 0 is none.
    public static let criticalStage = "SetCriticalStage"
    /// Who killed an actor, set on the victim as it dies.
    public static let killer = "killer"
    /// The whole game hour of an actor's death, counted from the clock's start.
    public static let deathHour = "deathHour"
    /// On an actor: its first dead moment is over, which a rise by a Reanimate effect keeps
    /// (docs/skyrim/magic/raising-a-corpse.md#the-second-death).
    public static let deathHandled = "deathHandled"
    /// What each `Reset` of an actor changed in the death count of its base.
    public static let deadCountChange = "deadCountChange"
    public static let destroyed = "destroyed"
    public static let destructionStage = "destructionStage"
    public static let destructionDamage = "destructionDamage"
    /// The game day this actor last caught the player pickpocketing.
    public static let pickpocketCaughtDay = "pickpocketCaughtDay"
    /// The crime faction that catch was charged to, until a guard settles it.
    public static let pickpocketCaughtFaction = "pickpocketCaughtFaction"
    /// `ObjectReference.IgnoreFriendlyHits`: the player's blows never turn the actor.
    public static let ignoreFriendlyHits = "ignoreFriendlyHits"
    /// On the player: the last actor that attacked them.
    public static let lastHostileActor = "lastHostileActor"

    /// On the player: `Game.TeachWord` learned the word of power.
    public static func wordKnown(_ word: ReferenceKey) -> String {
        "wordKnown:\(word)"
    }

    /// On the player: the word is unlocked, by `Game.UnlockWord` or a dragon soul.
    public static func wordUnlocked(_ word: ReferenceKey) -> String {
        "wordUnlocked:\(word)"
    }

    /// On an actor: `Actor.AddShout` gave it the shout.
    public static func shout(_ shout: ReferenceKey) -> String {
        "shout:\(shout)"
    }

    /// The value `Location.SetKeywordData` stores for one keyword.
    public static func keywordData(_ keyword: ReferenceKey) -> String {
        "keywordData:\(keyword)"
    }
}

nonisolated public enum ConditionFunctionsScriptState {
    public static func installScriptState(_ registry: inout ConditionFunctionRegistry) {
        // The run-on's flag, false until a script sets it, as the matching native reads.
        let flags: [String: (index: UInt16, flag: String)] = [
            "GetIsAlerted": (91, ScriptedStateName.alerted),
            "GetRestrained": (244, ScriptedStateName.restrained),
            "GetPlayerTeammate": (453, ScriptedStateName.playerTeammate),
            "IsAllowedToFly": (698, ScriptedStateName.allowFlying),
            "IsInFavorState": (635, ScriptedStateName.doingFavor),
            "GetTalkedToPC": (50, ScriptedStateName.talkedToPlayer),
            "HasBeenEaten": (127, ScriptedStateName.eaten),
            "IsBleedingOut": (580, ScriptedStateName.bleedingOut),
            "GetNoBleedoutRecovery": (694, ScriptedStateName.noBleedoutRecovery)
        ]
        for (name, entry) in flags.sorted(by: { $0.key < $1.key }) {
            registry.register(ConditionFunction(index: entry.index, name: name) { call in
                call.referenceKey().flatMap { key in
                    Self.scriptState(call, of: key)
                        .map { ConditionFunctions.isTrue($0.flag(entry.flag) == true) }
                }
            })
        }
        // `ptLocation`; a location is cleared once a script calls `SetCleared`.
        registry.register(ConditionFunction(
            index: 250, name: "GetLocationCleared", parameter1: .formID
        ) { call in
            guard let location = ConditionFunctions.parameterKey(call, call.parameter1) else {
                return .failure(.unresolvedParameter(250))
            }
            return Self.scriptState(call, of: location).map {
                ConditionFunctions.isTrue($0.flag(ScriptedStateName.cleared) == true)
            }
        })
        installKeywordData(&registry)
        installShout(&registry)
        installPlayerMarks(&registry)
        installPlayerDeals(&registry)
        ConditionFunctionsScriptState.ConditionFunctionsRecordedEvents
            .installRecordedEvents(&registry)
    }

    private static func installShout(_ registry: inout ConditionFunctionRegistry) {
        // `ptShout`: true when the run-on's equipped shout is the parameter.
        registry.register(ConditionFunction(
            index: 579, name: "GetEquippedShout", parameter1: .formID
        ) { call in
            guard let shout = ConditionFunctions.parameterKey(call, call.parameter1) else {
                return .failure(.unresolvedParameter(579))
            }
            return call.referenceKey().flatMap { key in
                Self.scriptState(call, of: key).map { _ in
                    ConditionFunctions
                        .isTrue(call.context.scriptedState.equippedShout(of: key) == shout)
                }
            }
        })
    }

    /// Keyword data reads 0 until `SetKeywordData` stores a value, as `GetKeywordData` does.
    private static func installKeywordData(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(
            index: 606, name: "GetKeywordDataForLocation", parameter1: .formID,
            parameter2: .formID
        ) { call in
            keywordData(
                call,
                index: 606,
                location: ConditionFunctions.parameterKey(call, call.parameter1)
            )
        })
        // Parameter 1 is a location alias of the owning quest.
        registry.register(ConditionFunction(
            index: 608, name: "GetKeywordDataForAlias", parameter1: .integer, parameter2: .formID
        ) { call in
            let location = call.parameter1.flatMap(call.aliasLocation)
            return keywordData(call, index: 608, location: location.map(ReferenceKey.init))
        })
        registry.register(ConditionFunction(
            index: 651, name: "GetKeywordDataForCurrentLocation", parameter1: .formID
        ) { call in
            call.referenceKey().flatMap { reference in
                guard let current = call.context.data.currentLocation(of: reference) else {
                    return .failure(.unavailableData(.location))
                }
                return keywordData(
                    call, index: 651, location: ReferenceKey(resolved: current),
                    keyword: call.parameter1
                )
            }
        })
    }

    private static func keywordData(
        _ call: ConditionCall, index: UInt16, location: ReferenceKey?
    ) -> Result<Float, ConditionFailure> {
        keywordData(call, index: index, location: location, keyword: call.parameter2)
    }

    private static func keywordData(
        _ call: ConditionCall, index: UInt16, location: ReferenceKey?,
        keyword parameter: Condition.Parameter?
    ) -> Result<Float, ConditionFailure> {
        guard let location, let keyword = parameter.flatMap({ formKey(call, $0.asFormID) }) else {
            return .failure(.unresolvedParameter(index))
        }
        return Self.scriptState(call, of: location).map {
            $0.value(ScriptedStateName.keywordData(keyword)) ?? 0
        }
    }

    /// A keyword is a base record, never an alias fill, whatever the alias flag says.
    private static func formKey(_ call: ConditionCall, _ id: FormID) -> ReferenceKey? {
        if let target = call.context.formIDTranslation?.target {
            return ReferenceKey.resolve(id, using: target)
        }
        guard
            let plugin = call.context.data.sourcePlugin,
            let resolved = call.context.data.keywords?.resolvedID(id, fromPlugin: plugin)
        else { return nil }
        return ReferenceKey(resolved: resolved)
    }

    static func scriptState(
        _ call: ConditionCall, of key: ReferenceKey
    ) -> Result<ScriptedReferenceState, ConditionFailure> {
        guard let state = call.context.scriptedState.state(of: key) else {
            return .failure(.unavailableData(.scriptState))
        }
        return .success(state)
    }
}
