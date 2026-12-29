import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyNavigation
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `CombatReportsAdapter` reads from the session.
@MainActor
public protocol CombatReportsHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var controllerRumble: any ControllerRumblePort { get }
    var crime: any CrimePort { get }
    var dialogue: any DialoguePort { get }
    var furniture: any FurniturePort { get }
    var magic: any MagicPort { get }
    var magicWorld: any MagicWorldPort { get }
    var perception: any PerceptionPort { get }
    var progression: any ProgressionPort { get }
    var scripts: any ScriptPort { get }
    var storyWorld: any StoryWorldPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public final class CombatReportsAdapter {
    public let game: any CombatReportsHost
    public let actorFacts: CombatActorFactsAdapter

    init(game: any CombatReportsHost, actorFacts: CombatActorFactsAdapter) {
        self.game = game
        self.actorFacts = actorFacts
    }
}

extension CombatReportsAdapter: ScriptHitReporting, SkillUseReporting, SpellHitApplying,
    WeaponEnchantmentApplying {}

extension CombatReportsAdapter {
    /// Every landed blow passes here, so assault is noticed in one place.
    @discardableResult
    public func reportScriptHit(_ landed: ScriptHitEvent) -> Int {
        var hit = landed
        hit.isFromNobody = landed.isFromNobody || hit.aggressor != .player && actorFacts
            .residentActor(key: hit.aggressor) == nil
        if hit.isFromNobody {
            game.crime.noteStrikeWithoutKiller(on: hit.target)
        } else if !hit.startsNoFight {
            noteAttack(hit)
        }
        if !hit.isNonHostile, leavesAlive(hit) {
            game.furniture.stand(hit.target, exit: .quick)
        }
        if !hit.startsNoFight {
            CombatHitLines(game: game, actorFacts: actorFacts).speakCombatLines(for: hit)
        }
        rumbleWeapon(for: hit)
        return hit.tellsScripts ? game.scripts.runtime?.queueOnHit(hit) ?? 0 : 0
    }

    /// Whether the target lives on. The death step comes after the blow, and a killed actor
    /// leaves its seat by the instant exit
    /// (docs/skyrim/scripting/condition-functions-states.md#quick-and-instant-exits).
    private func leavesAlive(_ hit: ScriptHitEvent) -> Bool {
        guard actorFacts.residentActor(key: hit.target)?.isDead != true else { return false }
        guard let health = actorFacts.health(of: hit.target), health.current <= 0 else {
            return true
        }
        return ZeroHealthOutcome(
            flags: game.scripts.bridge?.actorFlags(of: hit.target) ?? [],
            isKilledByPlayer: hit.aggressor == .player
        ) != .dies
    }

    /// The loop hears of the player's own blows from its weapon, which knows who may turn on
    /// the player.
    private func noteAttack(_ hit: ScriptHitEvent) {
        let wasHostile = actorFacts.hostility(of: hit.target) == .hostile
        if !hit.isNonHostile {
            game.combat.loop?.noteAttackSeen(by: hit.aggressor, on: hit.target)
            game.magic.archetypeActions.endCalm(of: hit.target)
            game.crime.reportAssault(
                on: hit.target, wasHostile: wasHostile, aggressor: hit.aggressor
            )
        }
        game.perception.runtime?.noteAttack(by: hit.aggressor, on: hit.target)
        if hit.aggressor != .player {
            game.combat.loop?.noteHit(on: hit.target, by: hit.aggressor)
        }
        game.scripts.bridge?.recordHit(hit)
    }

    /// The player's own weapon blow shakes the controller with the weapon's Rumble tab.
    private func rumbleWeapon(for hit: ScriptHitEvent) {
        guard
            hit.aggressor == .player, !hit.isBlast,
            hit.delivery == .melee || hit.delivery == .ranged,
            let source = hit.source,
            let weapon = game.combatRecords?.inventoryBaselines?.items.weapon(source)
        else { return }
        game.controllerRumble.weapon(weapon.rumble)
    }

    /// The trespass line a guard's warning also says. An actor with no such line stays
    /// silent, as a skeever does.
    public func sayWarning(by key: ReferenceKey, to target: ReferenceKey) {
        game.storyWorld.sayTopic("TRES", speaker: key, lookAt: target)
    }

    /// The `BASH` combat line an NPC says when its bash starts.
    public func sayBash(by key: ReferenceKey, to target: ReferenceKey) {
        game.storyWorld.sayTopic("BASH", speaker: key, lookAt: target)
    }

    @discardableResult
    public func reportSkillUse(_ use: SkillUseEvent) -> Float {
        game.progression.reportSkillUse(use)
    }

    public func touchRunes(_ touch: RuneTouch) {
        game.magic.touchRunes(touch)
    }

    @discardableResult
    public func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        game.magicWorld.applySpellHit(hit)
    }

    @discardableResult
    public func applyWeaponEnchantment(_ hit: WeaponEnchantmentHit) -> WeaponEnchantmentReport? {
        game.magic.weaponEnchantments.applyWeaponEnchantment(hit)
    }

    public func payWeaponEnchantment(
        _ profile: ItemEnchantmentProfile, by attacker: ReferenceKey
    ) -> Bool {
        game.magic.weaponEnchantments.payWeaponEnchantment(profile, by: attacker)
    }

    public func applyWeaponPoison(_ hit: WeaponPoisonHit) {
        game.magic.weaponEnchantments.applyWeaponPoison(hit)
    }

    @discardableResult
    public func applyWeaponEnhancement(attacker: ReferenceKey, target: ReferenceKey) -> Int {
        game.magic.worldArchetypeActions.applyWeaponEnhancement(attacker: attacker, target: target)
    }

    public func spellLanded(_ payload: SpellPayload, at point: SIMD3<Float>) {
        game.magic.worldArchetypeActions.spellLanded(payload, at: point)
    }
}

/// The combat lines a landed blow makes its aggressor and its target say.
@MainActor
struct CombatHitLines {
    let game: any CombatReportsHost
    let actorFacts: CombatActorFactsAdapter

    /// An NPC aggressor may call out its attack and an NPC target its hurt, each held back
    /// by its own `SpeechTimerSettings` window and chance. A hit below
    /// `fCombatSpeakHitThreshold` of the target's health stays silent. A spell hit speaks
    /// no hurt line here, because its pain reaction does.
    func speakCombatLines(for hit: ScriptHitEvent) {
        let now = game.storyWorld.sceneSeconds
        let maximum = actorFacts.health(of: hit.target)?.maximum ?? 0
        let hurtSpeaks = hit.delivery != .spell
            && game.dialogue.speechTimers.hitSpeaks(damage: hit.damage, maximumHealth: maximum)
        var lines: [(NPCSpeechLine, ReferenceKey)] = hit.scriptAggressor
            .map { [(.combatAttack, $0)] } ?? []
        if hurtSpeaks {
            lines.append((.combatHit, hit.target))
        }
        for (line, speaker) in lines where speaker != .player {
            guard
                let id = game.dialogue.combatLine(line, speaker: speaker, now: now),
                let info = game.dialogue.runtime?.dialogue.info(id)
            else { continue }
            let seconds = game.storyWorld.lineDuration(of: info, speaker: speaker)
            game.storyWorld.speak(
                info: id, speaker: speaker, lookAt: nil,
                seconds: seconds ?? SceneLine.defaultSeconds
            )
        }
    }
}
