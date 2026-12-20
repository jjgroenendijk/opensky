// App side of the beast forms: which form the player has taken, the activation gate a
// beast meets, and the debug switch. The change scripts do the rest through their
// natives. The rules live in `PlayerBeastForm` (docs/skyrim/actors/beast-forms.md).

import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `BeastFormWorldAdapter` reads from the session.
@MainActor
public protocol BeastFormWorldHost: AnyObject, SendableMetatype {
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var menuWorld: any MenuWorldPort { get }
    var scripts: any ScriptPort { get }
    var actorRecords: (any ActorRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

public final class BeastFormWorldAdapter {
    public let game: any BeastFormWorldHost

    public init(game: any BeastFormWorldHost) {
        self.game = game
    }

    public var form: PlayerBeastForm {
        let flag = game.scripts.bridge?.scriptedState(of: .player)
            .flag(ScriptedStateName.beastForm) == true
        return PlayerBeastForm.resolve(beastFormFlag: flag, raceEditorID: playerRace?.editorID)
    }

    /// The debug switch: `UnequipAll`, the form's race, and `SetBeastForm`, without the rest
    /// of the change scripts. Worn clothes would hide the beast skin, and they have no model
    /// for a beast race. `.none` restores the race. False when the race is not loaded.
    public func force(_ wanted: PlayerBeastForm) -> Bool {
        let race: FormID?
        switch wanted {
        case .none: race = nil
        case .werewolf: race = raceFormID(editorID: PlayerBeastForm.werewolfRace)
        case .vampireLord: race = raceFormID(editorID: PlayerBeastForm.vampireLordRace)
        case .otherBeast: return false
        }
        guard wanted == .none || race != nil else { return false }
        if wanted.isBeast {
            _ = game.inventory.scriptItems.scriptUnequipAll(on: .player)
        }
        game.scripts.bridge?.updateScriptedState(of: .player) {
            $0.setFlag(ScriptedStateName.beastForm, wanted.isBeast ? true : nil)
        }
        // A beast form has no first-person rig, as `Game.ForceThirdPerson` in the scripts says.
        if wanted.isBeast, let session = game.gameSession, session.movementMode.isPlayerControlled {
            session.setMovementMode(.thirdPerson)
        }
        return game.menuWorld.setRace(of: .player, to: race)
    }

    private var races: [UInt32: Race] {
        game.actorRecords?.actorValueBaselines?.resolver?.races ?? [:]
    }

    var playerRace: Race? {
        game.worldState.component(PlayerIdentityState.self, for: .player)
            .flatMap { races[$0.race.rawValue] }
    }

    private func raceFormID(editorID: String) -> FormID? {
        races.first { $0.value.editorID == editorID }.map { FormID($0.key) }
    }
}

extension BeastFormWorldAdapter: BeastFormWorldPort {}
