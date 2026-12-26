// A script can disable an actor and enable it again before its cell is rebuilt, so the actor
// never leaves the loaded world. In the game an enable starts its AI and its behaviour graph anew
// (docs/skyrim/world/furniture-instant-entry.md#an-exterior-cell-that-attaches).

import OpenSkyFormatsESM
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `EnabledActorsStep` resets of an actor that is enabled again.
public protocol EnabledActorsHost: AnyObject, SendableMetatype {
    var actorGraphs: any ActorGraphPort { get }
    var combatWorld: any CombatWorldPort { get }
    var dragonFlight: any DragonFlightPort { get }
    var idleWorld: any IdleWorldPort { get }
    var mounts: any MountPort { get }
    var packages: any PackagePort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

final class EnabledActorsStep {
    private let game: any EnabledActorsHost
    /// The first journal entry this step has not read.
    private var cursor: UInt64 = 0
    /// The actors enabled again that still load, with the seconds a flyer has left.
    private var waiting: [ReferenceKey: Float] = [:]
    /// How long the 3D of an enabled flyer loads (docs/opensky/unverified-values.md).
    static let flyerLoadSeconds: Float = 1
    private static let disabled = ReferenceEnableState.disabled.erased

    init(game: any EnabledActorsHost) {
        self.game = game
    }

    /// The game queues the 3D of an enabled actor, and seats the actor when its graph is built.
    /// Here that is the build of its cell. A flyer waits for `flyerLoadSeconds`.
    func advance(by delta: Float) {
        let entries = game.worldState.journalEntries(since: cursor)
        cursor = game.worldState.nextJournalSequence
        for key in waiting.keys {
            waiting[key]? -= delta
        }
        for entry in entries where entry.newValue == Self.disabled {
            waiting[entry.key] = nil
        }
        for key in Self.enabledAgain(in: entries) where key != .player {
            waiting[key] = Self.flyerLoadSeconds
        }
        for actor in waiting.keys.sorted() {
            if game.combatWorld.actorFlies(actor) {
                loadFlyer(actor)
            } else {
                loadWalker(actor)
            }
        }
    }

    /// A disabled dragon can leave and come back before its load ends, and its scene still
    /// changes its package then. So it starts anew at the end, whatever happened before.
    private func loadFlyer(_ actor: ReferenceKey) {
        guard waiting[actor].map({ $0 <= 0 }) == true else { return }
        waiting[actor] = nil
        guard
            game.streamer.residentActorPlacement(key: actor) != nil,
            game.mounts.drive?.mount != actor, game.dragonFlight.phase(of: actor) != .perched
        else { return }
        startAnew(actor)
    }

    /// An actor that left with its cell starts anew by itself when it comes back.
    private func loadWalker(_ actor: ReferenceKey) {
        let cell = game.streamer.residentActorPlacement(key: actor)?.cell
        guard cell.map(game.streamer.awaitsRebuild) != true else { return }
        waiting[actor] = nil
        guard cell != nil, game.mounts.drive?.mount != actor else { return }
        startAnew(actor)
    }

    /// The flight ends first, because a dragon that leaves its perch still asks for an idle.
    private func startAnew(_ actor: ReferenceKey) {
        game.dragonFlight.startAnew(actor)
        game.idleWorld.idles.startAnew(actor)
        game.actorGraphs.startAnew(actor)
        game.packages.startAnew(actor)
    }

    /// The references that an entry enables after a write had disabled them, and that no later
    /// entry disables. A first enable of a hidden reference has no such write.
    static func enabledAgain(in entries: [WorldStateJournalEntry]) -> Set<ReferenceKey> {
        var enabled: Set<ReferenceKey> = []
        for entry in entries where entry.kind == .enableState {
            if entry.newValue == disabled {
                enabled.remove(entry.key)
            } else if entry.oldValue == disabled {
                enabled.insert(entry.key)
            }
        }
        return enabled
    }
}
