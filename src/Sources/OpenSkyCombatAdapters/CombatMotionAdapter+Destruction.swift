// The walls and objects a weapon can strike: the hit event and damage go through the script
// bridge. See docs/skyrim/scripting/papyrus-destruction.md#in-the-game and
// docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object.

import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionInterface
import OpenSkyWorldState
import simd

extension CombatMotionAdapter {
    /// A weapon hit is external damage, so Ignore External Damage holds it.
    public func damageDestructible(
        _ object: ReferenceKey, amount: Float, by attacker: ReferenceKey?
    ) -> Bool {
        game.effectsWorld.applyDestructionDamage(amount, to: object, by: attacker)
    }

    public func destructibleKey(reference: FormID) -> ReferenceKey? {
        residentEntries().first { $0.formID == reference && $0.placedReference != nil }?.key
    }

    private func residentEntries() -> [RuntimeReferenceEntry] {
        let streamer = game.streamer
        if let interior = streamer.interiorScene {
            return interior.references.sortedEntries()
        }
        return streamer.composition.cells.values.flatMap { $0.references.sortedEntries() }
    }
}

extension CombatMotionAdapter {
    public func strikeSurface(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
        let streamer = game.streamer
        let shapes = streamer.collisionCandidates(overlapping: query.bounds)
            + streamer.terrainCollisionCandidates(overlapping: query.bounds)
        return ShapeSweeper.firstHit(
            query: query, shapes: shapes.filter { SurfaceSwing.meets(layer: $0.layer) }
        )
    }

    public func objectWasHit(_ hit: ScriptHitEvent) {
        game.scripts.runtime?.queueOnHit(hit)
        if game.streamer.dynamicBodies.body(for: hit.target) != nil {
            game.scripts.bridge?.setActorCause(hit.aggressor, on: hit.target)
        }
    }

    public func isGhost(_ key: ReferenceKey) -> Bool {
        game.scripts.bridge?.actorFlags(of: key)?.contains(.ghost) ?? false
    }

    /// Both sounds of a strike on a surface, each inside its own maximum distance.
    func playSounds(of strike: SurfaceStrikeImpact, at position: SIMD3<Float>) {
        for sound in strike.sounds where isHeard(sound, at: position) {
            playSound(sound, at: position)
        }
    }

    func isHeard(_ sound: FormID, at position: SIMD3<Float>) -> Bool {
        guard
            let listener = game.gameSession?.freeFlyCamera.position,
            let limit = maximumDistance(of: sound)
        else { return true }
        return SurfaceStrikeImpact.isHeard(
            at: position, from: listener, maximumDistance: limit
        )
    }

    /// Nil when the sound's output model does not weaken it with distance.
    private func maximumDistance(of sound: FormID) -> Float? {
        guard
            let store = game.combatRecords?.soundStore,
            let resolved = attempt({ try store.resolveAny(sound) }),
            let model = resolved.descriptor.outputModel
        else { return nil }
        return game.effectsWorld.effects.records.outputModels
            .resolve(model, fromPlugin: EffectsBasePlugin.name)
            .flatMap { OutputModelProfile(model: $0.record).attenuation?.maximumDistance }
    }
}
