// The Shout package procedure: the actor turns to face its target, then voice casts
// the highest word of the shout. See docs/engine/shouts.md#an-npc-shout.

import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AIPackageShoutAdapter` reads from the session.
@MainActor
public protocol AIPackageShoutHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var magic: any MagicPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `AIWorldAdapter`: a Shout package's turn and voice cast.
public struct AIPackageShoutAdapter {
    public let game: any AIPackageShoutHost
}

extension AIPackageShoutAdapter {
    /// `PTDA` object type code of a shout.
    static let shoutObjectType: UInt32 = 0x1C

    func shout(
        _ selector: Package.Target?, by actor: ReferenceKey, at target: ReferenceKey?,
        references: AIPackageActsAdapter.References
    ) -> PackageActionResult {
        guard
            let holder = game.actorWorld.actorValueHolder(for: actor),
            let spell = spell(of: selector, holder: holder, references: references)
        else { return .failed }
        guard
            let target,
            let shouter = game.actorWorld.combatActor(key: actor),
            let aim = game.actorWorld.combatActor(key: target)?.feet
        else { return .retry(afterSeconds: ShoutPackageAim.retrySeconds) }
        guard ShoutPackageAim.faces(yaw: shouter.yaw, from: shouter.feet, to: aim) else {
            game.streamer.faceActor(actor, towards: aim)
            return .retry(afterSeconds: ShoutPackageAim.turnCheckSeconds)
        }
        guard game.magic.shoutVoice.npcShout(spell, by: holder) else {
            return .retry(afterSeconds: ShoutPackageAim.retrySeconds)
        }
        return .lasts(seconds: ShoutPackageAim.castSeconds)
    }

    /// The highest word of the named shout, or of the first shout the actor has for
    /// the shout type.
    private func spell(
        of selector: Package.Target?,
        holder: ActorValueHolder,
        references: AIPackageActsAdapter.References
    ) -> ReferenceKey? {
        guard let selector else { return nil }
        if selector.kind == .objectType {
            guard selector.value == Self.shoutObjectType else { return nil }
            return game.magic.shoutVoice.npcShouts(of: holder).lazy
                .compactMap(Self.highestSpell).first
        }
        return references.shoutSpell(for: selector)
    }

    static func highestSpell(of shout: ResolvedShout) -> ReferenceKey? {
        shout.words.last(where: { $0.spell != nil })?.spell
            .map { ReferenceKey(resolved: $0.id) }
    }
}
