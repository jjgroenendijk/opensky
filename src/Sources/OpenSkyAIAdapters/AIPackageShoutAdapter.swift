// The Shout package procedure: the actor gets up and turns to face its target, any
// reference, or only its head, waits while another actor blocks the line, then voice
// casts the highest word of the shout and waits until it is spoken. See
// docs/skyrim/magic/shouts.md#an-npc-shout.

import Foundation
import OpenSkyAIPackages
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `AIPackageShoutAdapter` reads from the session.
@MainActor
public protocol AIPackageShoutHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var aiRecords: (any AIRecordsPort)? { get }
    var aiWorld: any AIWorldPort { get }
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
    var dragonFlightWorld: any DragonFlightWorldPort { get }
    var furniture: any FurniturePort { get }
    var inventory: any InventoryPort { get }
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
            guard progress != .spoken else { return .done }
            turn(actor, for: request, aimPoint: aimPoint)
            return wait
        }
        // A selector that gives no shout waits for ever; it does not fail.
        guard let spell = spell(of: request.selector, holder: holder, namedSpell: namedSpell)
        else { return wait }
        if let wait = readiness(of: actor, for: request, aimPoint: aimPoint) {
            return wait
        }
        return start(spell, for: request, by: holder)
    }

    /// A voice busy with another cast loses it, and the procedure ends without a shout.
    private func start(
        _ spell: ReferenceKey, for request: Request, by holder: ActorValueHolder
    ) -> PackageActionResult {
        let voice = game.magic.shoutVoice
        guard (voice.npcVoiceCast(of: holder.key)?.words ?? 0) == 0 else {
            voice.interruptVoice(of: holder.key)
            return .done
        }
        if let target = request.target {
            _ = voice.startPackageShout(
                spell, at: target, by: holder, justHeadtracks: request.options.justHeadtracks
            )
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
            turn(actor, for: request, aimPoint: aimPoint)
            guard faces(shouter, target: target, at: aim) else { return wait }
        }
        if request.options.holdsWhenBlocked, isBlocked(shouter, target: target, at: aim) {
            return wait
        }
        return nil
    }

    /// The package asks for the turn on each update, also while the actor shouts.
    private func turn(
        _ actor: ReferenceKey, for request: Request,
        aimPoint: (ReferenceKey) -> SIMD3<Float>?
    ) {
        guard
            !request.options.justHeadtracks, let target = request.target, target != actor,
            let aim = aimPoint(target)
        else { return }
        game.streamer.faceActor(
            actor, towards: aim, toleranceDegrees: ShoutPackageAim.turnToleranceDegrees
        )
    }

    private func faces(
        _ shouter: CombatActorObservation, target: ReferenceKey, at aim: SIMD3<Float>
    ) -> Bool {
        let stance = ShoutStance(
            feet: shouter.feet, yaw: shouter.yaw, height: shouter.capsule.height * shouter.scale,
            isFlying: game.dragonFlightWorld.isFlying(shouter.key),
            aimedWeapon: holdsAimedWeapon(shouter.key)
                ? weaponPoint(of: shouter.key) ?? shouter.feet : nil
        )
        let tolerance = (game.aiRecords?.gameSettings)
            .map(ShoutPackageAim.toleranceDegrees(store:))
        return ShoutPackageAim.faces(
            stance,
            target: ShoutTarget(
                position: game.aiWorld.packageActorPosition(target) ?? aim, aim: aim,
                isDeadActor: game.aiWorld.packageActorActivity(target) == .dead
            ),
            toleranceDegrees: tolerance ?? ShoutPackageAim.vanillaToleranceDegrees
        )
    }

    private func holdsAimedWeapon(_ actor: ReferenceKey) -> Bool {
        let held = game.inventory.scriptItems.scriptEquippedWeapon(on: actor, leftHand: false)
        guard
            let weapon = held.flatMap(\.self),
            let kind = game.inventory.itemDefinitions?.weapon(weapon)?.animationType
        else { return false }
        return [.bow, .crossbow, .staff].contains(kind)
    }

    /// The `Weapon` node of the drawn body.
    private func weaponPoint(of actor: ReferenceKey) -> SIMD3<Float>? {
        guard
            let placed = game.streamer.referenceEntry(key: actor)?.placedActor,
            let node = game.animatedPose(for: actor)?.first(where: {
                $0.key.caseInsensitiveCompare("Weapon") == .orderedSame
            })?.value
        else { return nil }
        let frame = game.streamer.drawnFrame(
            of: actor, placed: placed.placement, scale: placed.scale
        )
        let point = (frame.actorToWorld * node).columns.3
        return SIMD3(point.x, point.y, point.z)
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
