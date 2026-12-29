public import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
public import OpenSkySessionInterface

/// What `AgentGameplayReadout` reads from the session.
@MainActor
public protocol AgentGameplayReadoutHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
}

/// The pain reactions, the burning torch, and an NPC's voice cast, for the state reads.
@MainActor
public struct AgentGameplayReadout {
    public let game: any AgentGameplayReadoutHost

    /// The last pain reactions (docs/skyrim/combat/hit-reactions.md#pain-reaction).
    public func painState() -> AgentJSON {
        .array(game.combat.painReactions.map { reaction in
            ["actor": .string("\(reaction.actor)"), "cause": .string(reaction.cause.rawValue)]
        })
    }

    /// The player's burning torch and its time left (docs/skyrim/formats/lighting.md#ligh).
    public func torchState() -> AgentJSON {
        let burn = game.inventory.torchBurn
        guard let item = burn.item else { return .null }
        return ["item": .formID(item.rawValue), "secondsLeft": .init(burn.secondsLeft)]
    }

    /// The actor's voice cast, voice recovery, and the voice power lines of its last cast
    /// (docs/skyrim/magic/shouts.md#an-npc-shout).
    public func voiceState(of key: ReferenceKey) -> AgentJSON {
        guard let voice = game.magic.shoutVoice.npcVoiceCast(of: key) else { return .null }
        return [
            "spell": voice.spell.map { .string($0.description) } ?? .null,
            "words": .init(voice.words),
            "seconds": .init(voice.seconds),
            "recovery": .init(voice.recoverySeconds),
            "recoveryLength": voice.recoveryLength.map { .init($0) } ?? .null,
            "breath": voice.breathSeconds.map { .init($0) } ?? .null,
            "lines": .array(voice.lines.map(AgentJSON.string))
        ]
    }
}
