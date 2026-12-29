// Summoned and reanimated actors as pure rules: how many one caster commands, and which
// one goes when a new one passes the limit. CK wiki "Magic Effect": Summon Creature
// "Summons the specified creature, placing them under the caster's control"; Reanimate
// "If the target is dead, reanimate them". See docs/skyrim/magic/archetypes.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyMagicInterface

/// The bonds a load brought back, until their actors act on them.
nonisolated struct LoadedBonds {
    var toRejoin: [CommandedActor] = []
    /// Raised actors whose bodies have not loaded yet. One saved in its get-up is still dead.
    var toRaise: [CommandedActor] = []
}

nonisolated enum SummonCore {
    /// UESP "Skyrim:Conjuration": Twin Souls lets the player have "two atronachs or
    /// reanimated zombies", and adds 1 at entry point 68, so the base is 1.
    static let baseCommandLimit: Float = 1

    /// `commanded` with `actor` added. Past `limit`, the caster's actors whose effects have
    /// run longest go. `age` is the seconds an actor's effect has run, nil without one; such
    /// an actor goes first.
    static func commanding(
        _ actor: CommandedActor, in commanded: [CommandedActor], limit: Int,
        age: (CommandedActor) -> Float?
    ) -> (kept: [CommandedActor], released: [CommandedActor]) {
        var kept = commanded + [actor]
        var released: [CommandedActor] = []
        while kept.count(where: { $0.caster == actor.caster }) > max(1, limit) {
            // The first of equals, so actors of the same age go in the order they came.
            let oldest = kept.indices.filter { kept[$0].caster == actor.caster }.max {
                let (left, right) = (age(kept[$0]) ?? .infinity, age(kept[$1]) ?? .infinity)
                return left == right ? $0 > $1 : left < right
            }
            guard let oldest else { break }
            released.append(kept.remove(at: oldest))
        }
        return (kept: kept, released: released)
    }

    /// The actor that the end of effect `sequence` on `holder` releases.
    static func ending(
        _ sequence: UInt64, on holder: ReferenceKey, in commanded: [CommandedActor]
    ) -> Int? {
        commanded.firstIndex { $0.holder == holder && $0.sequence == sequence }
    }
}
