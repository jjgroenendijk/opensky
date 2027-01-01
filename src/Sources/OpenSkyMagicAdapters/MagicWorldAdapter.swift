// App side of `MagicCoordinator`: builds its runtimes from the provider, steps
// them from the renderer's frame hooks, and answers `MagicWorld` from the
// session systems. The rules live in the coordinator (docs/opensky/core/coordinators.md).

import OpenSkyActorsInterface
import OpenSkyBehavior
public import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagic
public import OpenSkyMagicInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What `MagicWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol MagicWorldHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var combat: any CombatPort { get }
    var factions: any FactionPort { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var mapWorld: any MapWorldPort { get }
    var mountWorld: any MountWorldPort { get }
    var packages: any PackagePort { get }
    var runtimeState: any RuntimeStatePort { get }
    var scripts: any ScriptPort { get }
}

/// Answers `MagicWorld` from the session systems `game` owns.
/// Every host a `MagicWorldAdapter` part reads, all one object.
public typealias MagicWorldHosts = MagicArchetypeEffectsHost & MagicCastSoundsHost &
    MagicDisarmHost & MagicHazardHost & MagicHeldBodiesHost & MagicHeldMagicHost &
    MagicSpellDeliveryHost & MagicSummonShowHost & MagicSummonedActorsHost & MagicVoiceLinesHost &
    MagicWorldFactsHost &
    MagicWorldHost

public final class MagicWorldAdapter {
    public let game: any MagicWorldHost
    let hazardHost: any MagicHazardHost
    let disarmHost: any MagicDisarmHost
    let summonShowHost: any MagicSummonShowHost
    let heldBodies: MagicHeldBodiesAdapter
    let state = MagicPartState()

    let frames: MagicFrameSteps

    public var archetypeEffects: MagicArchetypeEffectsAdapter {
        frames.archetypeEffects
    }

    public var spellDelivery: MagicSpellDeliveryAdapter {
        frames.spellDelivery
    }

    public var heldMagic: MagicHeldMagicAdapter {
        frames.heldMagic
    }

    public var summonedActors: MagicSummonedActorsAdapter {
        frames.summonedActors
    }

    public var worldFacts: MagicWorldFactsAdapter {
        frames.worldFacts
    }

    /// Builds the session's magic runtimes, rules, and texts from the loaded data.
    public var sessions: MagicSessionBuilder {
        MagicSessionBuilder(game: game)
    }

    public init(game: some MagicWorldHosts) {
        self.game = game
        hazardHost = game
        disarmHost = game
        summonShowHost = game
        heldBodies = MagicHeldBodiesAdapter(game: game)
        frames = MagicFrameSteps(hosts: game, state: state)
    }

    /// A hit from outside the magic frame steps runs its commands at once, so the
    /// hit effects and the ragdoll's push land in the same frame as the damage.
    @discardableResult
    public func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        SpellReports(owner: self).applySpellHit(hit)
    }

    /// Without a caster the effects get none, so nobody is blamed.
    @discardableResult
    public func castEnchantment(
        _ enchantment: ReferenceKey, from caster: ReferenceKey?, on targets: [ReferenceKey]
    ) -> [ReferenceKey] {
        SpellReports(owner: self).castEnchantment(enchantment, from: caster, on: targets)
    }

    public func noteSpellCast(_ spell: ReferenceKey, by caster: ReferenceKey) {
        SpellReports(owner: self).noteSpellCast(spell, by: caster)
    }

    /// Only the player rides.
    public func isOnFlyingMount(_ key: ReferenceKey) -> Bool {
        key == .player && !game.mountWorld.flyingMounts.isEmpty
    }

    public func caster(_ caster: ReferenceKey, mayHarm target: ReferenceKey) -> Bool {
        SpellFoes(combat: game.combat, factions: game.factions, packages: game.packages)
            .mayHarm(target, by: caster)
    }

    public func healthLossFactor(of victim: ReferenceKey) -> Float {
        game.combat.difficultyFactor(onDamageTo: victim)
    }

    public func refusesMagic(_ key: ReferenceKey) -> Bool {
        game.scripts.bridge?.actorFlags(of: key)?.contains(.ghost) == true
    }

    public func forgetPickpocketCatch(of key: ReferenceKey) {
        game.inventoryWorld.forgetPickpocketCatch(of: key)
    }

    /// The player is judged as `actor` now. An actor that was hostile to the player stops
    /// its combat; it is asked first, because it turns into an ally.
    public func playerDisguiseChanged(to actor: ReferenceKey?) {
        let factions = game.factions
        let enemy = actor.flatMap {
            $0 != .player && factions.hostility(of: $0) == .hostile ? $0 : nil
        }
        factions.disguisePlayer(as: actor)
        guard let enemy else { return }
        game.scripts.bridge?.stopActorCombat(enemy)
    }
}

extension MagicWorldAdapter: MagicWorld {}
extension MagicWorldAdapter: SpellHitApplying {}

/// One keyword asked of an actor's race and base form.
public struct ActorKeywordQuery: Hashable {
    public let keyword: ResolvedFormID
    public let forms: [FormID]
}

extension MagicWorldAdapter: MagicWorldPort {}

/// Builds the magic session data from the loaded data stores.
public struct MagicSessionBuilder {
    let game: any MagicWorldHost

    public func sessionData(
        provider: WorldDataStores,
        store worldState: WorldStateStore
    ) -> MagicSessionData {
        let settings = provider.gameSettings
        var data = MagicSessionData()
        if
            let values = game.actorValues.runtime,
            let store = provider.magicEffectStore,
            let pluginName = provider.magicItemPluginName
        {
            var effects = MagicEffectsData(
                values: values, store: store, pluginName: pluginName, conditionRegistry: .standard
            )
            effects.items = game.inventory.itemDefinitions
            effects.liveConditions = { [weak game] references in
                game?.runtimeState.conditionContext(indexing: references) ?? ConditionContext()
            }
            data.effects = effects
        }
        if
            let values = game.actorValues.runtime,
            let spells = provider.progression.spellStore,
            let equipSlots = provider.progression.equipSlotStore
        {
            data.casting = MagicCastingData(
                spellbook: SpellbookRuntime(
                    store: worldState,
                    spells: spells,
                    equipSlots: equipSlots,
                    equipment: game.inventory.equipment
                ),
                values: values,
                spellPluginName: provider.magicItemPluginName,
                baselines: provider.actorValueBaselines?.resolver
                    .map { ActorSpellBaselineResolver(actorValues: $0) }
            )
        }
        data.enchantments = provider.progression.enchantmentStore
        data.shouts = provider.shoutStore
        data.rules.spellCost = SpellCostSettings.resolve(store: settings)
        data.rules.soulTrap = SoulTrapSettings.resolve(store: settings)
        data.rules.holds = MagicHoldSettings.resolve(store: settings)
        data.rules.enchanting = EnchantingSettings.resolve(store: settings)
        data.rules.shouts = ShoutSettings.resolve(store: settings)
        data.rules.runes = RuneSettings.resolve(store: settings)
        data.rules.summons = SummonSettings.resolve(store: settings)
        data.rules.world = MagicWorldSettings.resolve(store: settings)
        data.rules.flyingMountSpells = Self.flyingMountSpells(provider: provider)
        data.texts.magic = MagicTexts.resolve(store: settings) { [game] in game.mapWorld.text($0) }
        data.texts.castNotices = game.mapWorld.settingTexts()
        data.texts.hitNotices = game.mapWorld.settingTexts()
        data.texts.enchanting = game.mapWorld.settingTexts()
        data.texts.souls = SoulTexts.resolve(store: settings) { [game] in game.mapWorld.text($0) }
        return data
    }

    static func flyingMountSpells(provider: WorldDataStores) -> FlyingMountSpellLists {
        func members(_ list: ResolvedFormID?) -> Set<ResolvedFormID> {
            guard let list, let flat = provider.formListStore?.flattened(list) else { return [] }
            return Set(flat.entries.compactMap(\.self))
        }
        return FlyingMountSpellLists(
            allowed: members(provider.effectRecords?.flyingMountAllowedSpells),
            refused: members(provider.effectRecords?.flyingMountRefusedSpells)
        )
    }
}

/// The magic parts over one host, and the frame steps that advance effects and casting.
final class MagicFrameSteps {
    let hosts: any MagicWorldHosts
    let state: MagicPartState

    init(hosts: any MagicWorldHosts, state: MagicPartState) {
        self.hosts = hosts
        self.state = state
    }

    var game: any MagicWorldHost {
        hosts
    }

    var archetypeEffects: MagicArchetypeEffectsAdapter {
        MagicArchetypeEffectsAdapter(
            game: hosts, state: state, heldMagic: heldMagic,
            spellDelivery: spellDelivery, voiceLines: MagicVoiceLinesAdapter(game: hosts),
            hazards: hosts
        )
    }

    var spellDelivery: MagicSpellDeliveryAdapter {
        MagicSpellDeliveryAdapter(
            game: hosts
        )
    }

    var heldMagic: MagicHeldMagicAdapter {
        MagicHeldMagicAdapter(
            game: hosts, state: state, summonedActors: summonedActors,
            spellDelivery: spellDelivery
        )
    }

    var castSounds: MagicCastSoundsAdapter {
        MagicCastSoundsAdapter(game: hosts, state: state)
    }

    var summonedActors: MagicSummonedActorsAdapter {
        MagicSummonedActorsAdapter(
            game: hosts
        )
    }

    var worldFacts: MagicWorldFactsAdapter {
        MagicWorldFactsAdapter(
            game: hosts
        )
    }

    /// Chained after regeneration and the Papyrus VM, on the same delta.
    func registerEffects(gameSession: GameSession) {
        let worldTick = gameSession.worldTick
        worldTick.register(.magicEffects) { [weak self, weak gameSession] delta in
            let coordinator = self?.game.magic
            guard coordinator?.effects != nil else { return }
            self?.archetypeEffects.run(coordinator?.frameStep.advanceEffects(delta: delta) ?? [])
            let hands = coordinator?.caster?.concentratingHands ?? []
            self?.castSounds.noteHeldCasts(hands)
            let scripted = coordinator?.scriptCasts.channels ?? []
            self?.heldMagic.launchHeldBeams(hands, scripted: scripted)
            self?.heldMagic.launchHeldFlames(
                hands, voices: coordinator?.shoutVoice.breathingVoices ?? [],
                scripted: scripted, delta: delta
            )
            self?.heldMagic.publishMagicLights()
            self?.heldMagic.publishSummonFades()
            gameSession?.motion.isPlayerParalysed = coordinator?.archetypeActions
                .influence(of: .player)
                .isParalysed ?? false
            let scales = coordinator?.timeScales ?? .normal
            gameSession?.magicTimeScale = scales.world
            gameSession?.playerTimeScale = scales.player
        }
    }

    /// A frame step, beside melee: a cast is timed against the rendered frame.
    func registerCasting(gameSession: GameSession) {
        gameSession.locomotion.answerGraphEvents = { [weak self] events in
            self?.game.magic.frameStep.hearPlayerGraph(events) ?? []
        }
        let frameSteps = gameSession.frameSteps
        frameSteps.register(.spellCasting) { [weak self, weak gameSession] _ in
            guard let coordinator = self?.game.magic, coordinator.caster != nil, let gameSession
            else { return }
            let locomotion = gameSession.locomotion
            let isPlayerControlled = gameSession.movementMode.isPlayerControlled
            let delta = locomotion.archeryIntent.deltaTime
            let events = locomotion.graphEvents.drain(locomotion.magicEventConsumer)
            var intent = CastingIntent(
                leftHeld: locomotion.meleeIntent.block,
                rightHeld: locomotion.archeryIntent.drawing,
                deltaTime: delta
            )
            intent.hasGraph = locomotion.graph != nil
            let commands = coordinator.frameStep.advanceCasting(
                intent,
                isPlayerControlled: isPlayerControlled,
                events: events,
                weaponsDrawn: self?.game.combat.meleeWeaponInHand
            )
            self?.archetypeEffects.run(commands)
            self?.archetypeEffects.run(coordinator.shoutVoice.advanceShout(
                held: locomotion.isShoutHeld,
                delta: delta,
                events: events,
                isPlayerControlled: isPlayerControlled
            ))
            let graphs = self?.archetypeEffects.game.actorGraphs
            self?.archetypeEffects.run(coordinator.shoutVoice.advanceNPCShouts(delta: delta) {
                let graph = $0 == .player ? locomotion.graph : graphs?.instance(of: $0)
                return graph?.variable(named: NPCVoiceGraphNames.isShouting)
                    .map { $0.realValue != 0 }
            })
        }
    }
}

extension MagicWorldAdapter {
    /// Spell hits, enchantment casts, and cast notes passed to the session.
    struct SpellReports {
        let owner: MagicWorldAdapter
    }
}

extension MagicWorldAdapter.SpellReports {
    /// A hit from outside the magic frame steps runs its commands at once, so the
    /// hit effects and the ragdoll's push land in the same frame as the damage.
    @discardableResult
    func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        let report = owner.game.magic.applySpellHit(hit)
        owner.archetypeEffects.run(owner.game.magic.frameStep.takeCommands())
        return report
    }

    /// Without a caster the effects get none, and the cast sends no hit event and blames
    /// nobody (docs/skyrim/combat/explosions.md#damage).
    func castEnchantment(
        _ enchantment: ReferenceKey, from caster: ReferenceKey?, on targets: [ReferenceKey]
    ) -> [ReferenceKey] {
        guard
            let spell = owner.game.magic.enchantmentStore?.enchantment(key: enchantment)?
                .staffSpell
        else { return [] }
        var reached: [ReferenceKey] = []
        for target in targets {
            var payload = spell.payload(caster: caster ?? enchantment)
            payload.hasNoCaster = caster == nil
            if target == caster, payload.isHostile {
                continue
            }
            applySpellHit(SpellHit(payload: payload, targets: [SpellHitTarget(key: target)]))
            reached.append(target)
        }
        return reached
    }

    func noteSpellCast(_ spell: ReferenceKey, by caster: ReferenceKey) {
        let scripts = owner.game.scripts
        scripts.runtime?.queueSpellCast(spell, by: caster)
        owner.frames.castSounds.noteCast(spell, by: caster)
    }
}
