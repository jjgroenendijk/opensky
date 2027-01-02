// App side of visual and audio effects: hands the load-order effect records
// to the image-space resolve, the explosion runtime, and the effects
// coordinator; routes spell hits; and steps debris and effects each frame.
// The rules live in the coordinators (docs/opensky/rendering/visual-effects.md).

public import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
public import OpenSkyEffects
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `EffectsWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol EffectsWorldHost: AnyObject, SendableMetatype {
    var cinematicCamera: any CinematicCameraPort { get }
    var combat: any CombatPort { get }
    var effects: any EffectsPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
    var hazardWorld: any HazardWorldPort { get }
    var hazards: any HazardPort { get }
    var magic: any MagicPort { get }
    var ragdoll: any RagdollPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var streamer: any CellStreamerPort { get }
    var audioFileSystem: (any GameFileSource)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Every host an `EffectsWorldAdapter` part reads, all one object.
public typealias EffectsWorldHosts = EffectsBlastsHost & EffectsBodyImpulsesHost &
    EffectsDestructionHost & EffectsEffectPlacementHost &
    EffectsHazardLooksHost & EffectsHeldLightsHost & EffectsLocatorHost & EffectsTrapBlameHost &
    EffectsTrapControlHost & EffectsTrapWeaponHost & EffectsWorldHost

public final class EffectsWorldAdapter {
    public let game: any EffectsWorldHost
    public let state: EffectsPartState
    let frames: EffectsFrameStep

    let hosts: any EffectsWorldHosts

    var frameLooks: EffectsFrameLooks {
        frames.frameLooks
    }

    public var bodyImpulses: EffectsBodyImpulsesAdapter {
        EffectsBodyImpulsesAdapter(
            game: hosts, effects: effects, locator: locator, worldState: hosts.worldState,
            state: state
        )
    }

    var locator: EffectsLocatorAdapter {
        EffectsLocatorAdapter(game: hosts)
    }

    public var trapControl: EffectsTrapControlAdapter {
        EffectsTrapControlAdapter(
            game: hosts, state: state, bodyImpulses: bodyImpulses, locator: locator,
            weapons: EffectsTrapWeapon(game: hosts)
        )
    }

    var trapBlame: EffectsTrapBlameAdapter {
        EffectsTrapBlameAdapter(game: hosts)
    }

    public var blasts: EffectsBlastsAdapter {
        EffectsBlastsAdapter(game: hosts, state: state)
    }

    public var effectPlacement: EffectsEffectPlacementAdapter {
        EffectsEffectPlacementAdapter(game: hosts, state: state)
    }

    public init(
        game: some EffectsWorldHosts,
        now: @escaping () -> Date
    ) {
        hosts = game
        self.game = game
        state = EffectsPartState()
        frames = EffectsFrameStep(hosts: game, state: state, now: now)
    }

    public var effects: any EffectsPort {
        game.effects
    }

    public func nextHazardKey() -> ReferenceKey {
        state.nextHazardKey()
    }

    /// The visual, image-space, and sound side of one landed spell.
    public func handleSpellHit(_ event: SpellHitEvent) {
        spellHits.handleSpellHit(event)
    }

    /// The explosion runtime the combat coordinator owns. Without effect records it
    /// has no world, and nothing detonates.
    public func makeExplosions() -> ExplosionRuntime {
        ExplosionSetup(owner: self).make()
    }
}

extension EffectsWorldAdapter {
    /// Builds the explosion runtime over the effect records and the image-space swap.
    struct ExplosionSetup {
        let owner: EffectsWorldAdapter

        func make() -> ExplosionRuntime {
            let game = owner.game
            guard let records = game.combatRecords?.effectRecords else {
                return ExplosionRuntime()
            }
            let explosions = ExplosionRuntime(
                records: records,
                itemPlugin: EffectsBasePlugin.name,
                world: owner
            )
            explosions.impulses = owner.bodyImpulses.makeImpulses(world: owner)
            explosions.debrisPhysics = debrisPhysics()
            if let settings = game.combatRecords?.gameSettings {
                let swap = records.resolve(
                    ExplosionImageSpaceSwap.modifierFormID, fromPlugin: EffectsBasePlugin.name
                )
                .flatMap { records.recordType($0) == "IMAD" ? $0 : nil }
                explosions.imageSpaceSwap = ExplosionImageSpaceSwap.resolve(
                    store: settings, modifier: swap
                )
            }
            return explosions
        }

        /// Debris moves among the loose bodies of the loaded cells.
        private func debrisPhysics() -> DebrisPhysics? {
            owner.game.audioFileSystem.map { files in
                DebrisPhysics(
                    collisionModels: NIFCollisionLibrary(fileSystem: files),
                    bodies: EffectsDebrisBodiesAdapter(game: owner.game)
                )
            }
        }
    }
}

extension EffectsWorldAdapter: ExplosionWorld {}

extension EffectsWorldAdapter: EffectsWorld {}

extension EffectsWorldAdapter: EffectsWorldPort {}

/// The effects frame step: race looks, explosions, health cues, and body impulses.
final class EffectsFrameStep {
    /// A long frame steps as this, as for hazards.
    static let longestStep: Float = 0.25

    let hosts: any EffectsWorldHosts
    let state: EffectsPartState
    let frameLooks: EffectsFrameLooks
    var lastFrame: Date?
    let now: () -> Date

    init(hosts: any EffectsWorldHosts, state: EffectsPartState, now: @escaping () -> Date) {
        self.hosts = hosts
        self.state = state
        self.now = now
        frameLooks = EffectsFrameLooks(game: hosts, blastsHost: hosts, state: state)
    }
}

/// The spell-hit side of `EffectsWorldAdapter`: ragdoll notes and hit sounds.
struct EffectsSpellHits {
    let game: any EffectsWorldHost
    let effects: any EffectsPort
    let effectPlacement: EffectsEffectPlacementAdapter
    let state: EffectsPartState

    func handleSpellHit(_ event: SpellHitEvent) {
        guard let gameSession = game.gameSession else { return }
        effects.handleSpellHit(event)
        effects.detonateAreaExplosions(of: event)
        noteSpellHit(event.hit)
        playHitSounds(of: event, director: gameSession.soundDirector)
    }

    /// A hostile spell's push on a body it kills: the sum of its magnitudes as the
    /// damage, from where it landed. OpenSky's reading (docs/skyrim/physics/ragdoll.md).
    private func noteSpellHit(_ hit: SpellHit) {
        guard hit.payload.isHostile else { return }
        let damage = hit.payload.entries.reduce(0) { $0 + max($1.magnitude, 0) }
        for target in hit.targets {
            game.ragdoll.noteHit(
                CombatHitRecord(
                    damage: damage, kind: .spell, attacker: hit.payload.caster, origin: hit.impact
                ),
                on: target.key
            )
        }
    }

    /// Each effect's On Hit sound, at each struck actor. An Effects Persist effect's sound
    /// plays on the actor until the effect ends; any other plays once.
    private func playHitSounds(
        of event: SpellHitEvent,
        director: (any WorldAudioSoundDirectorPort)?
    ) {
        guard let director else { return }
        for link in event.links {
            guard let sound = link.hitSound else { continue }
            for target in event.targets(showing: link) {
                playHitSound(
                    sound,
                    until: soundEnd(of: link, on: target),
                    on: target,
                    director: director
                )
            }
        }
    }

    private func soundEnd(
        of link: SpellHitEffectLinks, on target: ReferenceKey
    ) -> LastingHitSounds.End? {
        if
            link.persists, let effect = link.magicEffect,
            game.worldState.component(ActiveEffectState.self, for: target)?
                .hasAwakeEffect(effect) == true
        {
            return .effect(effect)
        }
        return link.lastingSeconds.map { .seconds($0) }
    }

    private func playHitSound(
        _ sound: FormID,
        until end: LastingHitSounds.End?,
        on target: ReferenceKey,
        director: any WorldAudioSoundDirectorPort
    ) {
        guard let transform = effectPlacement.effectTransform(of: target) else { return }
        let origin = transform.columns.3
        let position = SIMD3(origin.x, origin.y, origin.z)
        guard let end else {
            director.forcePlaySound(formID: sound, position: position)
            return
        }
        if state.lastingHitSounds.start(sound, on: target, until: end) {
            director.stopSound(formID: sound, source: target)
        }
        director.playSound(formID: sound, source: target, at: position)
    }
}

/// The race-ability looks and the extra models of the effects frame step.
final class EffectsFrameLooks {
    let game: any EffectsWorldHost
    let blastsHost: any EffectsBlastsHost
    let state: EffectsPartState
    /// The race each actor had when its race abilities were looked at.
    var raceChecked: [ReferenceKey: FormID?] = [:]

    init(game: any EffectsWorldHost, blastsHost: any EffectsBlastsHost, state: EffectsPartState) {
        self.game = game
        self.blastsHost = blastsHost
        self.state = state
    }

    var effects: any EffectsPort {
        game.effects
    }

    var explosions: any ExplosionRuntimePort {
        game.combat.explosions
    }

    var blasts: EffectsBlastsAdapter {
        EffectsBlastsAdapter(game: blastsHost, state: state)
    }

    /// Debris pieces, projectiles, and runes, drawn beside the effects.
    func extraModels() -> [VisualEffectModel] {
        let debris = explosions.debris.map { piece in
            var model = VisualEffectModel(path: piece.path, transform: piece.transform)
            model.alphaFade = 1 - piece.opacity
            return model
        }
        return debris + blasts.projectileModels() + runeModels()
    }

    /// Each placed rune's projectile model, standing where it waits.
    func runeModels() -> [VisualEffectModel] {
        game.magic.runeMarkers.compactMap { rune in
            guard
                let link = rune.projectile,
                let model = game.combat.items?.projectileProfile(link)?.visuals.model
            else { return nil }
            var transform = matrix_identity_float4x4
            transform.columns.3 = SIMD4(rune.position, 1)
            var shown = VisualEffectModel(
                path: model, transform: transform,
                instanceID: EffectsBlastsAdapter.runeInstanceBase + rune.number
            )
            shown.addOns = .whenFlagged
            return shown
        }
    }

    /// The projectile light of each rune whose fuse blink is lit.
    func runeLights() -> [RenderPointLight] {
        let plugin = game.combat.explosions.itemPlugin
        return game.magic.runeMarkers.filter(\.isLit).compactMap { rune in
            rune.projectile.flatMap { game.combat.items?.projectileProfile($0)?.visuals.light }
                .flatMap { game.effects.records.resolve($0, fromPlugin: plugin) }
                .flatMap { blasts.renderLight($0, at: rune.position, strength: 1) }
        }
    }

    /// Lasting race-ability looks for actors that arrived, and their removal for
    /// actors that left.
    func attachRaceEffects(raceOf: (ReferenceKey) -> FormID?) {
        let resident = game.streamer.residentActorEntries()
        let keys = Set(resident.map(\.key))
        for gone in raceChecked.keys where !keys.contains(gone) {
            effects.detachAll(from: gone)
            raceChecked[gone] = nil
        }
        for entry in resident {
            let race = raceOf(entry.key)
            let checked = raceChecked[entry.key]
            guard checked != .some(race), let base = entry.placedActor?.base else { continue }
            if checked != nil {
                effects.detachLasting(from: entry.key)
            }
            raceChecked[entry.key] = .some(race)
            effects.attachLasting(
                game.magic.raceEffectLinks(base: base, actor: entry.key),
                to: entry.key
            )
        }
    }
}

/// The main-thread mesh library of the effects coordinator.
public enum EffectsMeshes {
    /// A main-thread library of its own: the cell build queue owns the other one.
    public static func meshes(
        provider: any CombatRecordsPort,
        renderer: Renderer
    ) -> MeshLibrary? {
        guard
            let fileSystem = provider.scriptFileSystem,
            let textures = attempt({ try TextureLibrary(
                fileSystem: fileSystem,
                device: renderer.device
            ) })
        else { return nil }
        return MeshLibrary(fileSystem: fileSystem, device: renderer.device, textures: textures)
    }
}

extension EffectsWorldAdapter {
    var spellHits: EffectsSpellHits {
        EffectsSpellHits(
            game: game, effects: effects, effectPlacement: effectPlacement, state: state
        )
    }
}
