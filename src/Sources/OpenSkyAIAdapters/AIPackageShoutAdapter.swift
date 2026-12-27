// The Shout package procedure: the actor gets up and turns to face its target, any
// reference, or only its head, waits while another actor blocks the line, then voice
// casts the highest word of the shout and waits until it is spoken. See
// docs/skyrim/magic/shouts.md#an-npc-shout.

import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AIPackageShoutAdapter` reads from the session.
@MainActor
public protocol AIPackageShoutHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var furniture: any FurniturePort { get }
    var magic: any MagicPort { get }
    var ragdoll: any RagdollPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `AIWorldAdapter`: a Shout package's turn and voice cast.
public struct AIPackageShoutAdapter {
    public let game: any AIPackageShoutHost
}

extension AIPackageShoutAdapter {
    /// `PTDA` object type code of a shout.
    static let shoutObjectType: UInt32 = 0x1C

    /// What one Shout procedure step asks for.
    struct Request {
        let selector: Package.Target?
        let target: ReferenceKey?
        let options: ShoutPackageOptions
    }

    /// `namedSpell` gives the spell of the highest word of the shout a selector names.
    /// `aimPoint` gives the point a target reference is aimed at, actor or not.
    func shout(
        _ request: Request, by actor: ReferenceKey,
        namedSpell: (Package.Target?) -> ReferenceKey?,
        aimPoint: (ReferenceKey) -> SIMD3<Float>?
    ) -> PackageActionResult {
        guard request.selector != nil, let holder = game.actorWorld.actorValueHolder(for: actor)
        else { return .failed }
        let voice = game.magic.shoutVoice
        // A shout under way: done once its spell is out and the voice is free.
        if let progress = voice.packageShout(of: actor) {
            return progress == .spoken ? .done : wait
        }
        // A selector that gives no shout waits for ever; it does not fail.
        guard let spell = spell(of: request.selector, holder: holder, namedSpell: namedSpell)
        else { return wait }
        if let wait = readiness(of: actor, for: request, aimPoint: aimPoint) {
            return wait
        }
        // A voice busy with another cast loses it, and the procedure ends without a shout.
        guard (voice.npcVoiceCast(of: actor)?.words ?? 0) == 0 else {
            voice.interruptVoice(of: actor)
            return .done
        }
        if let target = request.target {
            _ = voice.startPackageShout(spell, at: target, by: holder)
        }
        return wait
    }

    private var wait: PackageActionResult {
        .retry(afterSeconds: ShoutPackageAim.checkSeconds)
    }

    /// Nil once the actor is ready: it faces the target, or only looks at it with Just
    /// Headtrack, and nobody blocks a Hold When Blocked shout. A target that resolves to
    /// nothing is looked for again on the next update. No range is tested.
    private func readiness(
        of actor: ReferenceKey, for request: Request,
        aimPoint: (ReferenceKey) -> SIMD3<Float>?
    ) -> PackageActionResult? {
        guard
            let target = request.target,
            let shouter = game.actorWorld.combatActor(key: actor),
            let aim = aimPoint(target)
        else { return wait }
        if !request.options.justHeadtracks {
            if game.furniture.occupancies[actor] != nil {
                // A seated actor first gets up, and does nothing else on that update.
                game.furniture.stand(actor)
                return wait
            }
            if !ShoutPackageAim.faces(yaw: shouter.yaw, from: shouter.feet, to: aim) {
                game.streamer.faceActor(actor, towards: aim)
                return wait
            }
        }
        if request.options.holdsWhenBlocked, isBlocked(shouter, target: target, at: aim) {
            return wait
        }
        return nil
    }

    private func isBlocked(
        _ shouter: CombatActorObservation, target: ReferenceKey, at aim: SIMD3<Float>
    ) -> Bool {
        let others = game.actorWorld.combatActors().filter { other in
            other.key != shouter.key && other.key != target && !other.isDead
                && !game.ragdoll.knockdowns.isKnockedDown(other.key)
        }
        return ShoutPackageAim.isBlocked(
            shouter: (shouter.feet, shouter.yaw), target: aim, others: others.map(\.feet)
        )
    }

    /// The highest word of the named shout, or of the first shout the actor has for
    /// the shout type.
    private func spell(
        of selector: Package.Target?,
        holder: ActorValueHolder,
        namedSpell: (Package.Target?) -> ReferenceKey?
    ) -> ReferenceKey? {
        guard let selector else { return nil }
        if selector.kind == .objectType {
            guard selector.value == Self.shoutObjectType else { return nil }
            return game.magic.shoutVoice.npcShouts(of: holder).lazy
                .compactMap(Self.highestSpell).first
        }
        return namedSpell(selector)
    }

    static func highestSpell(of shout: ResolvedShout) -> ReferenceKey? {
        shout.words.last(where: { $0.spell != nil })?.spell
            .map { ReferenceKey(resolved: $0.id) }
    }
}
