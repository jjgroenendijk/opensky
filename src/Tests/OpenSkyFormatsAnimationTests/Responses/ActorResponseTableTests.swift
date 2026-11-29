import Foundation
import OpenSkyFormatsAnimation
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct ActorResponseTableTests {
    @Test func readsEventActionLinesWithoutCase() throws {
        let text = "weaponSwing : SwingAction\r\nidleChairGetUp : ChairExitAction\r\n\r\n"
        let table = try ActorResponseTable(data: Data(text.utf8))
        #expect(table.action(for: "IDLECHAIRGETUP") == "ChairExitAction")
        #expect(table.action(for: "weaponswing") == "SwingAction")
        #expect(table.action(for: "unknown") == nil)
        #expect(table.backup == nil)
    }

    @Test func aBackupLineNamesTheFallbackFile() throws {
        let actor = try ActorResponseTable(text: "idleSleepGetUp : BedExitAction\n")
        let player = try ActorResponseTable(
            text: "BackupResponse : ActorResponse\nidleChairGetUp : PlayerExitAction"
        )
        #expect(player.backup == "ActorResponse")
        #expect(player.action(for: "backupresponse") == nil)
        #expect(player.action(for: "idleChairGetUp", fallback: actor) == "PlayerExitAction")
        #expect(player.action(for: "idleSleepGetUp", fallback: actor) == "BedExitAction")
        #expect(player.action(for: "idleSleepGetUp") == nil)
    }

    @Test func theFirstLineOfAnEventWins() throws {
        let table = try ActorResponseTable(text: "a : First\nA : Second")
        #expect(table.action(for: "a") == "First")
    }

    @Test func aLineWithoutAnActionIsMalformed() {
        #expect(throws: ActorResponseError.malformed(line: 2)) {
            try ActorResponseTable(text: "a : First\nbroken line")
        }
        #expect(throws: ActorResponseError.malformed(line: 1)) {
            try ActorResponseTable(text: "a :   ")
        }
    }

    @Test func buildsFromADictionary() {
        let table = ActorResponseTable(actions: ["IdleBedGetUp": "X"], backup: "Other")
        #expect(table.action(for: "idlebedgetup") == "X")
        #expect(table.backup == "Other")
    }
}
