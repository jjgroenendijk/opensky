// Runes a cell places with `PGRE`: each waits armed on the ground, with no speed, until an
// actor walks over it. See docs/skyrim/physics/traps.md#hazards.

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyGameData

extension ProjectileRuntime {
    /// Replaces the placed runes of `cell` with `runes`. Each waits armed with no speed, in
    /// the cell's own position, until an actor sets it off.
    public func loadPlacedRunes(_ runes: [PlacedRuneSpec], in cell: CellSceneLocation) {
        replacePlacedRunes(in: cell) { nextID in
            runes.map { rune in
                var projectile = LiveProjectile(
                    id: nextID, shooter: rune.key, profile: rune.profile,
                    payload: .arrow(ArrowPayload(damage: Self.noDamage)),
                    launchPosition: rune.position, launchDirection: SIMD3(0, 1, 0), location: cell,
                    state: ProjectileFlightState(position: rune.position, velocity: .zero)
                )
                projectile.isPlaced = true
                projectile.ownerFaction = rune.ownerFaction
                nextID += 1
                return projectile
            }
        }
    }

    /// What a placed rune carries: its harm is in the explosion.
    static let noDamage = ArcheryDamageResult(
        bowDamage: 0, arrowDamage: 0, drawFraction: 0, applied: 0
    )
}
