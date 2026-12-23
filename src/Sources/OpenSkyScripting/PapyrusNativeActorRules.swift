// `Actor` natives over game rules: deferred kills, feeding, combat spells, paired idles,
// owned doors, ash piles, and the area stagger of `KnockAreaEffect`. Signatures are from
// <https://ck.uesp.net/wiki/Actor_Script>. See docs/skyrim/scripting/papyrus-world.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.ActorRulesNatives {
    static func installActorRules(into registry: inout PapyrusNativeRegistry) {
        installDeferredKill(into: &registry)
        installFeeding(into: &registry)
        installActorActions(into: &registry)
        installOwnedDoors(into: &registry)
        installKnockAreaEffect(into: &registry)
        installCreateDetectionEvent(into: &registry)
    }

    /// While a kill is deferred, zero health does not kill. Ending it lets the next
    /// death sweep kill an actor that is still at zero
    /// (<https://ck.uesp.net/wiki/EndDeferredKill_-_Actor>).
    private static func installDeferredKill(into registry: inout PapyrusNativeRegistry) {
        for (name, deferred) in [("StartDeferredKill", true), ("EndDeferredKill", false)] {
            scriptState("Actor", name, into: &registry) { _, bridge, key in
                bridge.updateScriptedState(of: key) {
                    $0.setFlag(ScriptedStateName.deferredKill, deferred ? true : nil)
                }
                return .returned(.none)
            }
        }
        scriptState("Actor", "IsInKillMove", into: &registry) { _, bridge, key in
            .returned(.boolean(bridge.ports.actorAI?.isInKillMove(key) ?? false))
        }
    }

    /// The idle trees the feeding natives play. Their children pick the bed, bedroll, or
    /// standing feed, and the standing or crouching cannibal, by the target.
    static let vampireFeedIdle = "IdleVampireFeed"
    static let cannibalFeedIdle = "IdleCannibalFeed"

    private static func installFeeding(into registry: inout PapyrusNativeRegistry) {
        // The event fires whether or not the animation plays (CK wiki, StartVampireFeed).
        scriptState("Actor", "StartVampireFeed", into: &registry) { call, bridge, key in
            guard
                let target = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
            else { return failure(call, "StartVampireFeed needs a target") }
            bridge.world?.scriptEvents.queueVampireFeed(feeder: key, target: target)
            _ = bridge.ports.actorAI?.playIdle(editorID: vampireFeedIdle, on: key, with: target)
            return .returned(.none)
        }
        scriptState("Actor", "StartCannibal", into: &registry) { call, bridge, key in
            guard
                let target = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
            else { return failure(call, "StartCannibal needs a target") }
            bridge.updateScriptedState(of: target) {
                $0.setFlag(ScriptedStateName.eaten, true)
            }
            _ = bridge.ports.actorAI?.playIdle(editorID: cannibalFeedIdle, on: key, with: target)
            return .returned(.none)
        }
    }

    private static func installActorActions(into registry: inout PapyrusNativeRegistry) {
        PapyrusNativeFunctions.CombatSpellApplyNatives
            .installCombatSpellApply(into: &registry)
        // A paired idle plays the target's half too. With no target the idle uses the
        // actor's combat target, and with neither it plays alone.
        scriptState("Actor", "PlayIdleWithTarget", into: &registry) { call, bridge, key in
            guard
                let ai = bridge.ports.actorAI,
                case let .plugin(plugin, objectID)? = objectArgument(call, at: 0)
                    .flatMap(bridge.referenceKey(for:))
            else { return failure(call, "PlayIdleWithTarget needs an idle and the actor AI") }
            let idle = ResolvedFormID(plugin: plugin, objectID: objectID)
            guard
                let target = objectArgument(call, at: 1).flatMap(bridge.referenceKey(for:))
                ?? bridge.natives.actor.combatRuntime?()?.combatTarget(of: key)
            else { return .returned(.boolean(ai.playIdle(idle, on: key))) }
            return .returned(.boolean(ai.playIdle(idle, on: key, with: target)))
        }
        scriptState("Actor", "ClearArrested", into: &registry) { _, bridge, key in
            bridge.updateScriptedState(of: key) {
                $0.setFlag("resistingArrest", nil)
                $0.setFlag("arrested", nil)
            }
            return .returned(.none)
        }
        scriptState("Actor", "MoveToPackageLocation", into: &registry) { call, bridge, key in
            guard let point = bridge.gameNatives.packageLocation?(key) else {
                return failure(call, "MoveToPackageLocation found no package location")
            }
            bridge.referenceRules.move(key, to: point)
            return .returned(.none)
        }
        scriptState("Actor", "ClearExtraArrows", into: &registry) { call, bridge, key in
            guard let clear = bridge.gameNatives.clearExtraArrows else {
                return failure(call, "ClearExtraArrows needs the running game")
            }
            _ = clear(key)
            return .returned(.none)
        }
        scriptState("Actor", "SetEyeTexture", into: &registry) { call, bridge, key in
            guard
                let set = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
            else {
                return .returned(.none)
            }
            guard let retexture = bridge.gameNatives.setEyeTexture else {
                return failure(call, "SetEyeTexture needs the running game")
            }
            _ = retexture(key, set)
            return .returned(.none)
        }
        installAshPile(into: &registry)
    }

    /// `AttachAshPile(Form akAshPileBase = None)`: the pile lies on the ground under the
    /// actor, and each links to the other, so activating the pile activates the actor.
    private static func installAshPile(into registry: inout PapyrusNativeRegistry) {
        scriptState("Actor", "AttachAshPile", into: &registry) { call, bridge, key in
            let base = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:))
                ?? defaultAshPile
            guard let pile = bridge.ports.trapWorld?.attachAshPile(base, to: key) else {
                return failure(call, "AttachAshPile could not place the pile")
            }
            bridge.updateScriptedState(of: key) { $0.setForm(ashPileName, pile) }
            bridge.updateScriptedState(of: pile) {
                $0.setForm(PapyrusWorldStateBridge.ashPileOwnerName, key)
            }
            return .returned(.none)
        }
    }

    static let ashPileName = ScriptedStateName.ashPile
    /// `DefaultAshPile1`. Its ID is below 0x800, the range the engine itself names.
    static let defaultAshPile = ReferenceKey.plugin(name: "Skyrim.esm", objectID: 0x1B)

    /// "This actor unlocks all teleport doors he owns in his current parent cell."
    private static func installOwnedDoors(into registry: inout PapyrusNativeRegistry) {
        scriptState("Actor", "UnLockOwnedDoorsInCell", into: &registry) { _, bridge, key in
            let cell = bridge.cellLocation(of: key)
            let base = bridge.formLists.resolvedBase(of: key)
            for entry in bridge.ports.references?.residentEntries() ?? [] {
                guard
                    let placed = entry.placedReference, placed.teleportDestination != nil,
                    bridge.cellLocation(of: entry.key) == cell,
                    owner(of: entry.key, placed, bridge) == base,
                    var lock = bridge.lockState(for: entry.key), lock.isLocked
                else { continue }
                lock.isLocked = false
                bridge.write(lock.erased, for: entry.key)
            }
            return .returned(.none)
        }
    }

    private static func owner(
        of key: ReferenceKey, _ placed: PlacedReference, _ bridge: PapyrusWorldStateBridge
    ) -> ReferenceKey? {
        if let scripted = bridge.stateLinks.scriptedOwner(of: key) {
            guard case let .actor(actor)? = scripted else { return nil }
            return actor
        }
        return placed.owner.flatMap(bridge.referenceKey(forFormID:))
    }

    /// `KnockAreaEffect(float afMagnitude, float afRadius)` staggers each actor at full AI
    /// detail in the sphere but the caller, with no push
    /// (docs/skyrim/scripting/papyrus-session-natives.md).
    private static func installKnockAreaEffect(into registry: inout PapyrusNativeRegistry) {
        scriptState("ObjectReference", "KnockAreaEffect", into: &registry) { call, bridge, key in
            guard
                let magnitude = float(call, at: 0), magnitude.isFinite,
                let radius = float(call, at: 1), radius.isFinite,
                let centre = PapyrusNativeFunctions.WorldPlaceNatives.position(of: key, bridge)
            else { return failure(call, "KnockAreaEffect needs a magnitude and a radius") }
            guard let trapWorld = bridge.ports.trapWorld else { return .deviated(.none, .stubbed) }
            guard radius > 0 else { return .returned(.none) }
            let actors = PapyrusNativeFunctions.FindReferencesNatives.findCandidates(
                bridge, filter: .actors, bases: [], around: (centre, radius)
            )
            for (actor, distance) in actors.sorted(by: { $0.key < $1.key }) where actor != key {
                let falloff = knockAreaStagger(magnitude, distance: distance, radius: radius)
                guard
                    let falloff, trapWorld.isAtFullAIDetail(actor),
                    !trapWorld.refusesAreaStagger(actor)
                else { continue }
                let strength = min(trapWorld.incomingStagger(falloff, on: actor), 1)
                guard strength > 0 else { continue }
                _ = trapWorld.staggerActor(actor, magnitude: strength)
            }
            return .returned(.none)
        }
    }

    /// The stagger before perks: full at the centre, none at the edge. Nil at 0.0001 or less.
    static func knockAreaStagger(_ magnitude: Float, distance: Float, radius: Float) -> Float? {
        let strength = magnitude * (radius * radius - distance * distance) / (radius * radius)
        return abs(strength) > 0.0001 ? strength : nil
    }

    /// `CreateDetectionEvent(Actor akOwner, int aiSoundLevel = 0)`: a sound of the owner
    /// at the receiver's place (docs/skyrim/ai/detection-events.md).
    private static func installCreateDetectionEvent(into registry: inout PapyrusNativeRegistry) {
        scriptState(
            "ObjectReference",
            "CreateDetectionEvent",
            into: &registry
        ) { call, bridge, key in
            guard
                let owner = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:)),
                let place = PapyrusNativeFunctions.WorldPlaceNatives.position(of: key, bridge)
            else { return failure(call, "CreateDetectionEvent needs an owner") }
            guard let trapWorld = bridge.ports.trapWorld else { return .deviated(.none, .stubbed) }
            trapWorld.createDetectionEvent(
                owner: owner, level: Float(integer(call, at: 1) ?? 0), at: place
            )
            return .returned(.none)
        }
    }
}

extension PapyrusNativeFunctions {
    /// `DoCombatSpellApply`, apart from the other actor rules.
    enum CombatSpellApplyNatives: PapyrusNativeArguments {}
}

extension PapyrusNativeFunctions.CombatSpellApplyNatives {
    static func installCombatSpellApply(into registry: inout PapyrusNativeRegistry) {
        // `DoCombatSpellApply(Spell akSpell, ObjectReference akTarget)`: the spell lands
        // on the target as this actor's cast, so resistances and hit events apply. A
        // disease rolls against the target's resistance first (docs/skyrim/magic/diseases.md).
        registry.register(PapyrusNativeFunction(
            scriptName: "Actor", functionName: "DoCombatSpellApply"
        ) { call, context in
            guard
                let bridge = context.world as? PapyrusWorldStateBridge,
                let key = call.receiver.flatMap(bridge.referenceKey(for:))
            else { return needsWorld(call) }
            guard
                let spell = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:)),
                let target = objectArgument(call, at: 1).flatMap(bridge.referenceKey(for:))
            else { return failure(call, "DoCombatSpellApply needs a spell and a target") }
            if bridge.spellEffects.isDisease(spell) {
                let resist = DiseaseContraction.resistIndex.flatMap {
                    bridge.roles.actors.actorState(for: target)?.value(at: $0)
                }
                if DiseaseContraction.contracts(resist: resist, roll: context.random.percent()) {
                    bridge.spellEffects.contractDisease(spell, on: target)
                }
                return .returned(.none)
            }
            guard bridge.roles.magic.castSpell(spell, from: key, at: target) else {
                return failure(call, "DoCombatSpellApply has no caster runtime or no such spell")
            }
            return .returned(.none)
        })
    }
}
