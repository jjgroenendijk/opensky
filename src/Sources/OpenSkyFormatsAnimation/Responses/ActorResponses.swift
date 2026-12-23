// The two response files of a load order. See docs/skyrim/formats/actor-responses.md.

import Foundation
public import OpenSkyFormatsAnimation

/// The two response files: every actor's, and the player's on top of it.
nonisolated public struct ActorResponses: Equatable, Sendable {
    public static let actorPath = "meshes\\responses\\actorresponse.txt"
    public static let playerPath = "meshes\\responses\\playercharacterresponse.txt"

    public var actor: ActorResponseTable
    public var player: ActorResponseTable

    public static let empty = Self(actor: ActorResponseTable(), player: ActorResponseTable())

    public init(actor: ActorResponseTable, player: ActorResponseTable) {
        self.actor = actor
        self.player = player
    }

    /// The action `event` asks of an actor. The player's file answers first, then the
    /// actor's for every event it lacks.
    public func action(for event: String, isPlayer: Bool) -> String? {
        isPlayer ? player.action(for: event, fallback: actor) : actor.action(for: event)
    }
}
