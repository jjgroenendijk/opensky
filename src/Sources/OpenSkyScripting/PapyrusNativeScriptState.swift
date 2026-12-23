// Natives that set a flag, number, or form link no other runtime holds, and the reads
// that answer it back. They live in `ScriptedReferenceState` on the receiver's form
// (the player's for `Game`). An unset flag reads false and an unset value reads 0.
// See docs/skyrim/scripting/papyrus-script-state.md.

import Foundation
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.ScriptStateNatives {
    /// One Bool a setter stores and an optional getter reads. The setter's first
    /// argument defaults to true, as most of them declare.
    private struct ScriptedFlag {
        let script: String
        let setter: String
        let getter: String?
        let name: String

        init(_ script: String, _ setter: String, _ getter: String, _ name: String) {
            self.script = script
            self.setter = setter
            self.getter = getter
            self.name = name
        }

        init(_ script: String, _ setter: String, _ name: String) {
            self.script = script
            self.setter = setter
            getter = nil
            self.name = name
        }
    }

    private static let scriptedFlags: [ScriptedFlag] = [
        ScriptedFlag("Actor", "SetGhost", ScriptedStateName.ghost),
        ScriptedFlag(
            "Actor",
            "SetPlayerTeammate",
            "IsPlayerTeammate",
            ScriptedStateName.playerTeammate
        ),
        ScriptedFlag("Actor", "SetAlert", "IsAlerted", ScriptedStateName.alerted),
        ScriptedFlag("Actor", "SetAllowFlying", "IsAllowedToFly", ScriptedStateName.allowFlying),
        ScriptedFlag("Actor", "SetAllowFlyingEx", ScriptedStateName.allowFlying),
        ScriptedFlag("Actor", "SetIntimidated", "IsIntimidated", "intimidated"),
        ScriptedFlag("Actor", "SetBribed", "IsBribed", ScriptedStateName.bribed),
        ScriptedFlag("Actor", "SetUnconscious", "IsUnconscious", ScriptedStateName.unconscious),
        ScriptedFlag("Actor", "SetRestrained", ScriptedStateName.restrained),
        ScriptedFlag(
            "Actor", "SetNoBleedoutRecovery", "GetNoBleedoutRecovery",
            ScriptedStateName.noBleedoutRecovery
        ),
        ScriptedFlag("Actor", "SetNotShowOnStealthMeter", ScriptedStateName.notShowOnStealthMeter),
        ScriptedFlag("Actor", "SetDontMove", "dontMove"),
        ScriptedFlag("Actor", "SetAttackActorOnSight", "attackActorOnSight"),
        ScriptedFlag("Actor", "SetHeadTracking", ScriptedStateName.headTracking),
        ScriptedFlag("Actor", "SetPlayerResistingArrest", "resistingArrest"),
        ScriptedFlag("Actor", "AllowBleedoutDialogue", "bleedoutDialogue"),
        ScriptedFlag("Actor", "AllowPCDialogue", ScriptedStateName.pcDialogue),
        ScriptedFlag("ObjectReference", "IgnoreFriendlyHits", ScriptedStateName.ignoreFriendlyHits),
        ScriptedFlag("ObjectReference", "SetNoFavorAllowed", "noFavorAllowed"),
        ScriptedFlag("ActorBase", "SetEssential", ScriptedStateName.essential),
        ScriptedFlag("ActorBase", "SetInvulnerable", ScriptedStateName.invulnerable),
        ScriptedFlag("ActorBase", "SetProtected", ScriptedStateName.protected),
        ScriptedFlag("Location", "SetCleared", "IsCleared", ScriptedStateName.cleared),
        ScriptedFlag(
            "Faction", "SetPlayerExpelled", "IsPlayerExpelled", ScriptedStateName.playerExpelled
        ),
        ScriptedFlag("Cell", "SetPublic", ScriptedStateName.publicCell)
    ]

    private static let recordFlagNames: Set<String> = [
        ScriptedStateName.ghost, ScriptedStateName.notShowOnStealthMeter,
        ScriptedStateName.essential, ScriptedStateName.protected, ScriptedStateName.invulnerable,
        ScriptedStateName.headTracking
    ]

    /// One `Actor` number a setter stores; the getter reads 0 until it is set.
    private static let scriptedValues: [(setter: String, getter: String?)] = [
        ("SetVoiceRecoveryTime", "GetVoiceRecoveryTime"),
        (ScriptedStateName.criticalStage, nil)
    ]

    /// One `Actor` form link a setter stores; `None` clears it.
    private static let scriptedForms: [(setter: String, name: String)] = [
        ("SetForcedLandingMarker", ScriptedStateName.forcedLandingMarker)
    ]

    public static func installScriptState(into registry: inout PapyrusNativeRegistry) {
        installDoingFavor(into: &registry)
        installAlpha(into: &registry)
        // Landing requests are allowed by default, so the flag stores the refusal.
        scriptState(
            "Game",
            "SetAllowFlyingMountLandingRequests",
            into: &registry
        ) { call, bridge, key in
            let allows = boolean(call, at: 0, default: true)
            bridge.updateScriptedState(of: key) {
                $0.setFlag(ScriptedStateName.flyingMountLandingRefused, allows ? nil : true)
            }
            return .returned(.none)
        }
        for flag in scriptedFlags {
            scriptState(flag.script, flag.setter, into: &registry) { call, bridge, key in
                let isSet = boolean(call, at: 0, default: true)
                // A flag the record also holds keeps false, so it hides the record's flag.
                // Head tracking is on until a script turns it off, so its false is kept too.
                let cleared: Bool? = recordFlagNames.contains(flag.name) ? false : nil
                bridge.updateScriptedState(of: key) {
                    $0.setFlag(flag.name, isSet ? true : cleared)
                }
                // A script clear plays no music and counts for no statistic
                // (docs/skyrim/quests/cleared-locations.md#scripts).
                if flag.name == ScriptedStateName.cleared, isSet {
                    bridge.updateScriptedState(of: key) {
                        $0.setFlag(ScriptedStateName.everCleared, true)
                    }
                }
                return .returned(.none)
            }
            guard let getter = flag.getter else { continue }
            scriptState(flag.script, getter, into: &registry) { _, bridge, key in
                .returned(.boolean(
                    bridge.scriptedState(of: key)
                        .flag(flag.name) ?? false
                ))
            }
        }
        for value in scriptedValues {
            scriptState("Actor", value.setter, into: &registry) { call, bridge, key in
                guard let number = float(call, at: 0), number.isFinite else {
                    return failure(call, "\(value.setter) needs a finite number")
                }
                bridge.scriptState
                    .updateScriptedState(of: key) { $0.setValue(value.setter, number) }
                return .returned(.none)
            }
            guard let getter = value.getter else { continue }
            scriptState("Actor", getter, into: &registry) { _, bridge, key in
                .returned(.float(
                    bridge.scriptedState(of: key)
                        .value(value.setter) ?? 0
                ))
            }
        }
        installScriptedForms(into: &registry)
        installKeywordData(into: &registry)
        PapyrusNativeFunctions.ScriptStateLinksNatives.installOwnership(into: &registry)
        PapyrusNativeFunctions.ScriptStateLinksNatives.installPlayerControls(into: &registry)
        PapyrusNativeFunctions.ScriptStateLinksNatives.installAddedForms(into: &registry)
    }

    /// `SetAlpha(alpha, abFade = false)`: the actor's drawn alpha jumps without a fade.
    private static func installAlpha(into registry: inout PapyrusNativeRegistry) {
        scriptState("Actor", "SetAlpha", into: &registry) { call, bridge, key in
            guard let alpha = float(call, at: 0), alpha.isFinite else {
                return failure(call, "SetAlpha needs a finite number")
            }
            let fades = boolean(call, at: 1, default: false)
            bridge.updateScriptedState(of: key) {
                $0.setValue(ScriptedStateName.alpha, alpha)
                $0.setFlag(ScriptedStateName.alphaFades, fades ? true : nil)
            }
            return .returned(.none)
        }
    }

    private static func installScriptedForms(into registry: inout PapyrusNativeRegistry) {
        for form in scriptedForms {
            scriptState("Actor", form.setter, into: &registry) { call, bridge, key in
                let link = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
                bridge.updateScriptedState(of: key) { $0.setForm(form.name, link) }
                return .returned(.none)
            }
        }
        installCrimeFaction(into: &registry)
        installLookAt(into: &registry)
    }

    /// With pathing the body turns to the target and the head does not
    /// (docs/skyrim/animation/body-turn.md#a-look-with-pathing).
    private static func installLookAt(into registry: inout PapyrusNativeRegistry) {
        scriptState("Actor", "SetLookAt", into: &registry) { call, bridge, key in
            let target = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
            let isPathed = boolean(call, at: 1, default: false)
            guard !isPathed || target != nil else { return .returned(.none) }
            let name = isPathed ? ScriptedStateName.bodyLookAt : ScriptedStateName.lookAt
            bridge.updateScriptedState(of: key) { $0.setForm(name, target) }
            return .returned(.none)
        }
        scriptState("Actor", "ClearLookAt", into: &registry) { _, bridge, key in
            bridge.updateScriptedState(of: key) {
                $0.setForm(ScriptedStateName.lookAt, nil)
                $0.setForm(ScriptedStateName.bodyLookAt, nil)
            }
            return .returned(.none)
        }
    }

    /// `None` leaves the actor without a crime faction. A faction that tracks no crime is
    /// ignored; one that does also takes the actor as a member.
    private static func installCrimeFaction(into registry: inout PapyrusNativeRegistry) {
        scriptState("Actor", "SetCrimeFaction", into: &registry) { call, bridge, key in
            guard let faction = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
            else {
                bridge.updateScriptedState(of: key) {
                    $0.setForm(ScriptedStateName.crimeFaction, nil)
                    $0.setFlag(ScriptedStateName.noCrimeFaction, true)
                }
                return .returned(.none)
            }
            guard let runtime = bridge.natives.faction.runtime(key) else {
                return failure(call, "SetCrimeFaction needs a session with faction data")
            }
            guard runtime.factions.faction(key: faction)?.faction.tracksCrime == true
            else { return .returned(.none) }
            bridge.updateScriptedState(of: key) {
                $0.setForm(ScriptedStateName.crimeFaction, faction)
                $0.setFlag(ScriptedStateName.noCrimeFaction, nil)
            }
            if runtime.rank(of: key, in: faction) == nil {
                runtime.join(key, to: faction, rank: 1, in: bridge.cellLocation(of: key))
            }
            return .returned(.none)
        }
    }

    /// `SetDoingFavor` also tells the session when the state changes, so the actor says
    /// its Favors tab line (<https://ck.uesp.net/wiki/Favors_Tab>).
    private static func installDoingFavor(into registry: inout PapyrusNativeRegistry) {
        let name = ScriptedStateName.doingFavor
        scriptState("Actor", "SetDoingFavor", into: &registry) { call, bridge, key in
            let isSet = boolean(call, at: 0, default: true)
            let was = bridge.scriptedState(of: key).flag(name) ?? false
            bridge.updateScriptedState(of: key) { $0.setFlag(name, isSet ? true : nil) }
            if was != isSet {
                bridge.natives.story.favorStateChanged?(key, isSet)
            }
            return .returned(.none)
        }
        scriptState("Actor", "IsDoingFavor", into: &registry) { _, bridge, key in
            .returned(.boolean(bridge.scriptedState(of: key).flag(name) ?? false))
        }
    }

    /// `SetKeywordData(Keyword, float)` and `float GetKeywordData(Keyword)` on a location.
    private static func installKeywordData(into registry: inout PapyrusNativeRegistry) {
        scriptState("Location", "SetKeywordData", into: &registry) { call, bridge, key in
            guard
                let keyword = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:)),
                let number = float(call, at: 1), number.isFinite
            else { return failure(call, "SetKeywordData needs a keyword and a number") }
            let name = ScriptedStateName.keywordData(keyword)
            bridge.updateScriptedState(of: key) { $0.setValue(name, number) }
            return .returned(.none)
        }
        scriptState("Location", "GetKeywordData", into: &registry) { call, bridge, key in
            guard
                let keyword = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
            else { return failure(call, "GetKeywordData needs a keyword") }
            let state = bridge.scriptedState(of: key)
            return .returned(.float(state.value(ScriptedStateName.keywordData(keyword)) ?? 0))
        }
    }
}
