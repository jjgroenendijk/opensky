// `openskycli game debug` commands that change the world as a script or a console line
// would, and `state music`: each goes through the same Papyrus world bridge the natives
// use. A form is the load-order FormID the reference game's console takes.

import Foundation
import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyRenderCore
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AgentChangesAdapter` reads from the session.
@MainActor
public protocol AgentChangesHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var audio: any AudioPort { get }
    var combat: any CombatPort { get }
    var combatWorld: any CombatWorldPort { get }
    var effects: any EffectsPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magic: any MagicPort { get }
    var perception: any PerceptionPort { get }
    var playerGrab: any PlayerGrabPort { get }
    var scripts: any ScriptPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `AgentWorldAdapter`, over its own narrow host.
struct AgentChangesAdapter {
    let hub: AgentHub
    let game: any AgentChangesHost
}

extension AgentChangesAdapter {
    func perform(_ change: AgentWorldChange) throws(AgentFailure) -> AgentJSON {
        switch change {
        case let .imageSpaceModifier(request): try Grants(owner: self).applyModifier(request)
        case let .cast(spell, caster, target): try cast(spell, from: caster, at: target)
        case let .spell(spell, reference, known): try setSpell(spell, on: reference, known: known)
        case let .equipSpell(spell, reference, hands, equipped):
            try equipSpell(spell, on: reference, hands: hands, equipped: equipped)
        case let .enable(reference, enabled): try setEnabled(reference, enabled: enabled)
        case let .delete(reference): try delete(reference)
        case let .lock(reference, locked): try setLocked(reference, locked: locked)
        case let .activate(reference, activator): try activate(reference, by: activator)
        case .release, .grab, .decal, .spawn, .damage, .impact, .detectionEvent, .shout,
             .combatStyle, .complexScene:
            try performOther(change)
        }
    }

    private func performOther(_ change: AgentWorldChange) throws(AgentFailure) -> AgentJSON {
        switch change {
        case let .release(sound): try releaseSound(sound)
        case let .grab(reference): try grab(reference)
        case let .decal(reference, height):
            try AgentSkinDecal(hub: hub, game: game).placeDecal(on: reference, height: height)
        case let .spawn(base, anchor): try spawn(base, at: anchor)
        case let .damage(reference, amount): try damage(reference, amount: amount)
        case let .impact(reference, impacts, node, direction, length):
            try playImpact(impacts, along: PapyrusImpactPick(
                source: self.reference(reference), node: node, direction: direction,
                length: length,
                appliesNodeRotation: false, usesNodeLocalRotation: false
            ))
        case let .detectionEvent(level): try makeDetectionEvent(level)
        case let .shout(shout, words): try Grants(owner: self).giveShout(shout, words: words)
        case let .combatStyle(reference, style): try setCombatStyle(style, on: reference)
        case let .complexScene(argument): try changeComplexScene(argument)
        default: throw AgentFailure(.unsupported, "this change has no handler")
        }
    }

    func musicState() -> AgentJSON {
        MusicReads(game: game).musicState()
    }

    private var bridge: any PapyrusWorldStateBridgePort {
        get throws(AgentFailure) {
            guard let bridge = game.scripts.bridge else { throw hub.notReady() }
            return bridge
        }
    }

    /// A base form or a reference by load-order FormID, loaded or not. A spawned
    /// reference's `FF` FormID names its generated key, as `formJSON` writes it.
    private func form(_ text: String) throws(AgentFailure) -> ReferenceKey {
        guard let formID = FormID(hexText: text) else {
            throw AgentFailure(.invalidArgument, "'\(text)' is not a hex FormID")
        }
        if let spawned = SpawnedReferenceIdentity.key(for: formID) {
            return spawned
        }
        guard let key = try bridge.referenceKey(forFormID: formID) else {
            throw AgentFailure(.notFound, "no form \(AgentJSON.formID(formID.rawValue))")
        }
        return key
    }

    /// `player`, `target`, or any reference by FormID, loaded or not.
    func reference(_ text: String) throws(AgentFailure) -> ReferenceKey {
        switch text.lowercased() {
        case "player", "target": try hub.resolveReference(text).key
        default: try form(text)
        }
    }

    func formJSON(_ key: ReferenceKey) throws(AgentFailure) -> AgentJSON {
        if key == .player {
            return .formID(FormID.playerReference.rawValue)
        }
        if let spawned = SpawnedReferenceIdentity.formID(for: key) {
            return .formID(spawned.rawValue)
        }
        return try bridge.localFormID(of: key).map { .formID($0.rawValue) } ?? .null
    }

    private func cast(
        _ spell: String, from caster: String, at target: String?
    ) throws(AgentFailure) -> AgentJSON {
        let spellKey = try form(spell)
        let casterKey = try reference(caster)
        let targetKey = try target
            .map { (text: String) throws(AgentFailure) in try reference(text) }
        let cast = try bridge.castSpell(spellKey, from: casterKey, at: targetKey, blame: nil)
        guard cast else { throw AgentFailure(.failed, "\(spell) could not be cast") }
        return try [
            "cast": .bool(cast), "caster": formJSON(casterKey),
            "target": targetKey.map { (key: ReferenceKey) throws(AgentFailure) in
                try formJSON(key)
            } ?? .null
        ]
    }

    private func setSpell(
        _ spell: String, on actor: String, known: Bool
    ) throws(AgentFailure) -> AgentJSON {
        let spellKey = try form(spell)
        let actorKey = try reference(actor)
        let changed = known
            ? try bridge.addSpell(spellKey, to: actorKey)
            : try bridge.removeSpell(spellKey, from: actorKey)
        return try ["ref": formJSON(actorKey), "changed": .bool(changed), "known": .bool(known)]
    }

    private func equipSpell(
        _ spell: String, on actor: String, hands: [String], equipped: Bool
    ) throws(AgentFailure) -> AgentJSON {
        let spellKey = try form(spell)
        let actorKey = try reference(actor)
        let bridge = try bridge
        var changed: [String: AgentJSON] = [:]
        for hand in hands {
            let source = hand == "left" ? CastingSource.left : .right
            changed[hand] = .bool(
                equipped
                    ? bridge.equipSpell(spellKey, source: source, on: actorKey)
                    : bridge.unequipSpell(spellKey, source: source, on: actorKey)
            )
        }
        return try [
            "ref": formJSON(actorKey), "equipped": .bool(equipped), "changed": .object(changed)
        ]
    }

    static func grant(
        _ shout: ReferenceKey, words: [ReferenceKey], to state: inout ScriptedReferenceState
    ) {
        state.setFlag(ScriptedStateName.shout(shout), true)
        for word in words {
            state.setFlag(ScriptedStateName.wordKnown(word), true)
            state.setFlag(ScriptedStateName.wordUnlocked(word), true)
        }
        state.setForm(ScriptedStateName.equippedShout, shout)
        state.setForm(ScriptedStateName.equippedPower, nil)
        state.setFlag(ScriptedStateName.shoutUnequipped, nil)
    }

    private func setEnabled(_ text: String, enabled: Bool) throws(AgentFailure) -> AgentJSON {
        let key = try reference(text)
        guard key != .player
        else { throw AgentFailure(.invalidArgument, "the player stays enabled") }
        try bridge.write(ReferenceEnableState(isEnabled: enabled).erased, for: key)
        let stored = try bridge.referenceState(for: key)?.enableState.isEnabled ?? enabled
        return try ["ref": formJSON(key), "enabled": .bool(stored)]
    }

    private func setCombatStyle(
        _ style: String?, on text: String
    ) throws(AgentFailure) -> AgentJSON {
        let key = try reference(text)
        if let style {
            try bridge.write(ReferenceCombatStyle(style: form(style)).erased, for: key)
        } else {
            game.worldState.reset(.combatStyle, for: key)
        }
        return try ["ref": formJSON(key), "style": combatStyle(of: key)]
    }

    /// Null for an actor without a style of its own.
    private func combatStyle(of key: ReferenceKey) throws(AgentFailure) -> AgentJSON {
        guard let set = game.worldState.component(ReferenceCombatStyle.self, for: key)
        else { return .null }
        return try formJSON(set.style)
    }

    private func delete(_ text: String) throws(AgentFailure) -> AgentJSON {
        let key = try reference(text)
        guard key != .player else { throw AgentFailure(.invalidArgument, "the player stays") }
        try bridge.write(ReferenceDeletionState.deleted.erased, for: key)
        let stored = try bridge.referenceState(for: key)?.deletion.isDeleted ?? true
        return try ["ref": formJSON(key), "deleted": .bool(stored)]
    }

    /// A reference with no lock gets the level a script's `Lock` gives it.
    private func setLocked(_ text: String, locked: Bool) throws(AgentFailure) -> AgentJSON {
        let key = try reference(text)
        var lock = try bridge.lockState(for: key)
            ?? ReferenceLockState(isLocked: false, level: Self.scriptLockLevel, key: nil)
        lock.isLocked = locked
        try bridge.write(lock.erased, for: key)
        return try [
            "ref": formJSON(key), "locked": .bool(locked), "level": .init(Int(lock.level))
        ]
    }

    /// Forced, as the native is, so the Ignore External Damage flag does not refuse it.
    private func damage(_ text: String, amount: Float) throws(AgentFailure) -> AgentJSON {
        let key = try reference(text)
        guard try bridge.damageDestructible(key, amount: amount, forced: true) else {
            throw AgentFailure(.notFound, "\(text) has no destruction data")
        }
        return try [
            "ref": formJSON(key),
            "healthLeft": bridge.destructionHealthLeft(of: key).map { .init($0) } ?? .null
        ]
    }

    private func playImpact(
        _ impacts: String, along pick: PapyrusImpactPick
    ) throws(AgentFailure) -> AgentJSON {
        let source = pick.source
        let dataSet = try form(impacts)
        guard let play = game.scripts.bridge?.gameNatives.playImpact else { throw hub.notReady() }
        return try ["ref": formJSON(source), "played": .bool(play(dataSet, pick))]
    }

    private func releaseSound(_ id: Int) throws(AgentFailure) -> AgentJSON {
        guard let audio = game.gameSession?.worldAudio else { throw hub.notReady() }
        guard audio.releaseSource(id: id) else {
            throw AgentFailure(.notFound, "no playing sound \(id)")
        }
        return ["id": .init(id), "released": .bool(true)]
    }

    /// The level `ObjectReference.Lock` gives a reference that has no XLOC.
    private static let scriptLockLevel: UInt8 = 1

    /// A script activation, so it is not an open action, as the native's own call.
    private func activate(
        _ text: String, by activatorText: String
    ) throws(AgentFailure) -> AgentJSON {
        let key = try reference(text)
        let activator = try reference(activatorText)
        let outcome = try bridge.activate(key, by: activator, togglesOpen: false)
        return try [
            "ref": formJSON(key), "by": formJSON(activator),
            "queuedEvents": .init(outcome.queuedEvents),
            "cappedByRecursion": .bool(outcome.cappedByRecursion)
        ]
    }

    private func spawn(_ base: String, at anchor: String) throws(AgentFailure) -> AgentJSON {
        let baseKey = try form(base)
        let anchorKey = try reference(anchor)
        let scripts = try bridge
        let placed = if anchorKey == .player, let session = game.gameSession {
            scripts.spawnReference(of: baseKey, placement: Self.spotInFront(of: session))
        } else {
            scripts.spawnReference(of: baseKey, at: anchorKey)
        }
        guard let placed else {
            throw AgentFailure(.failed, "\(base) could not be placed")
        }
        return try ["ref": formJSON(placed), "base": .string(base)]
    }

    /// How far in front of the player a spawn stands, so it does not start inside the player.
    private static let spawnDistance: Float = 128

    /// The spot ahead of the player, facing back toward the player.
    private static func spotInFront(of session: any GameSessionPort) -> PlacedReference.Placement {
        let yaw = session.freeFlyCamera.yaw
        let ahead = SIMD3<Float>(cosf(yaw), sinf(yaw), 0) * spawnDistance
        let heading = atan2f(-ahead.x, -ahead.y)
        return .init(
            position: session.walkController.feetPosition + ahead, rotation: [0, 0, heading]
        )
    }

    private func changeComplexScene(_ argument: Int) throws(AgentFailure) -> AgentJSON {
        guard let session = game.gameSession else { throw hub.notReady() }
        session.changeComplexScene(argument)
        return ["change": .init(argument == 0 ? -1 : 1)]
    }

    private func makeDetectionEvent(_ level: Float) throws(AgentFailure) -> AgentJSON {
        guard
            let runtime = game.perception.runtime,
            let feet = game.gameSession?.walkController.feetPosition
        else { throw hub.notReady() }
        runtime.noteSoundEvent(owner: .player, level: level, at: feet)
        return ["level": .init(level), "position": .init(feet)]
    }
}

/// Places a blade's skin decal on an actor, for the agent's decal change.
@MainActor
struct AgentSkinDecal {
    let hub: AgentHub
    let game: any AgentChangesHost

    /// A one-handed blade's hit on the actor's side that faces the player: its impact
    /// for the actor's race material, struck at the actor, so the decal rides the body.
    func placeDecal(on text: String, height: Float) throws(AgentFailure) -> AgentJSON {
        let key = try hub.resolveReference(text).key
        guard let actor = game.actorWorld.combatActor(key: key) else {
            throw AgentFailure(.invalidArgument, "\(text) is no loaded actor")
        }
        let material = game.combatWorld.impactMaterial(of: key)
        guard var impact = game.combatWorld.impact(
            dataSetEditorID: Self.bladeImpacts, material: material
        ) else { throw AgentFailure(.failed, "no blade impact for \(text)'s material") }
        impact.target = key
        impact.attacker = .player
        let player = game.gameSession?.walkController.feetPosition ?? actor.feet
        var toward = SIMD2(player.x - actor.feet.x, player.y - actor.feet.y)
        toward = simd_length(toward) > 0 ? simd_normalize(toward) : SIMD2(0, 1)
        let point = actor.feet + SIMD3(toward * Self.bodyRadius, height)
        let before = skinDecalBones(of: key).count
        game.combatWorld.playImpact(impact, at: point)
        let bones = skinDecalBones(of: key)
        return try [
            "ref": AgentChangesAdapter(hub: hub, game: game).formJSON(key),
            "position": .init(point),
            "placed": .bool(bones.count > before), "skinDecals": .array(bones.map { .string($0) })
        ]
    }

    /// The impact data set a one-handed sword's `INAM` names in Skyrim.esm.
    static let bladeImpacts = "WPNzBlade1HandImpactSet"

    /// The bone each skin decal on the actor rides, or `feet`.
    func skinDecalBones(of actor: ReferenceKey) -> [String] {
        let skin = game.effects.skinDecals
        return skin.owners.filter { $0.value == actor }.keys.sorted()
            .map { skin.bones[$0] ?? "feet" }
    }

    /// About the radius of a person's body, so the point lies on the skin, not inside it.
    static let bodyRadius: Float = 15
}

extension AgentChangesAdapter {
    /// The music director's state and the battle music decision.
    struct MusicReads {
        let game: any AgentChangesHost

        func musicState() -> AgentJSON {
            guard let music = game.audio.musicDirector?.readout else { return ["music": .null] }
            return [
                "musicType": .string(music.musicType),
                "musicTypeFormID": music.musicTypeFormID.map { .formID($0.rawValue) } ?? .null,
                "state": .string(music.state), "track": .init(music.trackPath),
                "trackIndex": .init(music.trackIndex), "trackCount": .init(music.trackCount),
                "elapsedSeconds": .init(music.elapsedSeconds), "paused": .bool(music.paused),
                "combat": .bool(music.combat), "special": .init(music.interruptedBySpecial),
                "scripted": .array(music.scriptedMusic.map { .formID($0.rawValue) }),
                "enabled": .bool(music.enabled), "refusal": .init(music.refusal),
                "ducked": .array(music.duckedTypes.map(AgentJSON.string)),
                "layers": .array(music.layerTracks.map(AgentJSON.string)),
                "stopping": .init(music.stoppingTracks),
                "threat": threatState()
            ]
        }

        /// The battle music decision: the player's strength, the enemies' total, and the result
        /// (docs/skyrim/combat/strength.md).
        func threatState() -> AgentJSON {
            guard let threat = game.combat.loop?.musicThreat else { return .null }
            return [
                "playerStrength": .init(threat.playerStrength),
                "enemyStrength": .init(threat.enemyStrength),
                "threatRatio": .init(threat.threatRatio),
                "fairFights": .init(threat.fairFights),
                "wanted": .bool(threat.wanted),
                "musicOn": .bool(threat.musicOn)
            ]
        }
    }

    /// Image space modifiers and shouts the agent gives.
    struct Grants {
        let owner: AgentChangesAdapter

        func applyModifier(_ request: AgentModifierRequest) throws(AgentFailure) -> AgentJSON {
            let game = owner.game
            guard let session = game.gameSession else { throw owner.hub.notReady() }
            let key = try owner.form(request.modifier)
            if request.remove {
                game.effects.stopModifier(
                    key,
                    fadeOut: request.fadeSeconds,
                    on: &session.imageSpace
                )
            } else {
                let started = game.effects.startModifier(
                    key, strength: request.strength, looping: request.crossFade,
                    fadeIn: request.fadeSeconds, on: &session.imageSpace
                )
                guard started else {
                    throw AgentFailure(.notFound, "\(request.modifier) is no image space modifier")
                }
            }
            return ["modifiers": session.imageSpace.modifiers.agentJSON]
        }

        /// The scripted state the shout natives write; the word notices and stats are left out.
        func giveShout(_ text: String, words count: Int) throws(AgentFailure) -> AgentJSON {
            let shoutKey = try owner.form(text)
            guard let shout = owner.game.magic.shouts[shoutKey] else {
                throw AgentFailure(.notFound, "\(text) is no shout")
            }
            let words = shout.words.compactMap(\.word).prefix(count)
                .map { ReferenceKey(resolved: $0.id) }
            try owner.bridge.updateScriptedState(of: .player) { state in
                AgentChangesAdapter.grant(shoutKey, words: Array(words), to: &state)
            }
            var taught: [AgentJSON] = []
            for word in words {
                try taught.append(owner.formJSON(word))
            }
            return try ["shout": owner.formJSON(shoutKey), "words": .array(taught)]
        }
    }
}
