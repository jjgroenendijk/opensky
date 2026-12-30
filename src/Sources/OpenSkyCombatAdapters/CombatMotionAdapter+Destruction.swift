// The walls and objects a weapon can strike: the hit event and damage go through the script
// bridge. See docs/skyrim/scripting/papyrus-destruction.md#in-the-game and
// docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object.

import OpenSkyCells
import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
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

    /// The dangers that have a body in the world.
    public func objectThreats() -> [DangerThreat] {
        game.effectsWorld.objectDangers.sorted { $0.key < $1.key }.compactMap { key, danger in
            game.streamer.dynamicBodies.body(for: key).map { body in
                DangerThreat(
                    id: .object(key), position: body.position, velocity: body.linearVelocity,
                    damage: danger.damage, radius: danger.radius
                )
            }
        }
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
        firstWorldHit(query) { SurfaceSwing.meets(layer: $0) }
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
}
