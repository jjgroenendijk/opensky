// A mod's response files move actions to other events; the engine keeps its vanilla names.

@testable import OpenSkyFormatsAnimation
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct ActorResponseChangesTests {
    /// One line per event the engine acts on, as the vanilla files have them.
    private static func vanilla(isPlayer: Bool) -> [String: String] {
        var actions: [String: String] = [:]
        for (action, events) in ActorResponses.engineEvents
            where ActorResponses.playerActions.contains(action) == isPlayer
        {
            events.forEach { actions[$0] = action }
        }
        return actions
    }

    private static func responses(
        actor changed: [String: String?] = [:], player own: [String: String] = [:]
    ) -> ActorResponses {
        var actor = vanilla(isPlayer: false)
        for (event, action) in changed {
            actor[event] = action
        }
        let player = vanilla(isPlayer: true).merging(own) { _, new in new }
        return ActorResponses(
            actor: ActorResponseTable(actions: actor),
            player: ActorResponseTable(actions: player, backup: "ActorResponse")
        )
    }

    @Test func theVanillaFilesAndMissingFilesChangeNothing() {
        #expect(Self.responses().eventChanges(isPlayer: true).isEmpty)
        #expect(Self.responses().eventChanges(isPlayer: false).isEmpty)
        let missing = ActorResponses.empty.eventChanges(isPlayer: true)
        #expect(missing.isEmpty)
        #expect(missing.engineEvent("weaponSwing") == "weaponSwing")
        #expect(missing.engineEvents(["a", "b"]) == ["a", "b"])
    }

    @Test func aRenamedEventStandsForTheVanillaOneAndTheOldNameForNothing() {
        let changes = Self.responses(
            actor: ["weaponSwing": nil, "mySwing": "WeaponRightSwingHandler"]
        ).eventChanges(isPlayer: false)
        #expect(changes.engineEvent("MYSWING") == "weaponSwing")
        #expect(changes.engineEvent("weaponSwing") == nil)
        #expect(changes.engineEvent("weaponLeftSwing") == "weaponLeftSwing")
        #expect(changes.engineEvents(["weaponSwing", "mySwing", "FootLeft"])
            == ["weaponSwing", "FootLeft"])
    }

    @Test func theStrengthAfterTheDotStays() {
        let changes = Self.responses(actor: ["Rumble": "CameraShakeHandler"])
            .eventChanges(isPlayer: false)
        #expect(changes.engineEvent("Rumble.0.5") == "CameraShake.0.5")
        #expect(changes.engineEvent("CameraShake.0.5") == "CameraShake.0.5")
    }

    @Test func anEventWithAnActionTheEngineLacksAsksForNothing() {
        let changes = Self.responses(actor: ["HitFrame": "MyHandler", "Mine": "MyHandler"])
            .eventChanges(isPlayer: false)
        #expect(changes.engineEvent("HitFrame") == nil)
        #expect(changes.engineEvent("Mine") == "Mine")
    }

    @Test func thePlayersOwnLineChangesOnlyThePlayer() {
        let responses = Self.responses(player: ["MyDraw": "RightHandWeaponDrawHandler"])
        #expect(responses.eventChanges(isPlayer: true).engineEvent("MyDraw") == "weaponDraw")
        #expect(responses.eventChanges(isPlayer: false).engineEvent("MyDraw") == "MyDraw")
    }

    @Test func aVanillaNameFindsTheEventTheFilesListNow() {
        let changes = Self.responses(
            actor: ["idleChairGetUp": nil, "myGetUp": "ChairFurnitureExitHandler"]
        ).eventChanges(isPlayer: false)
        #expect(changes.listedEvent(for: "IdleChairGetUp") == "mygetup")
        #expect(changes.listedEvent(for: "IdleBedGetUp") == "IdleBedGetUp")
        let gone = Self.responses(actor: ["idleChairGetUp": nil])
            .eventChanges(isPlayer: false)
        #expect(gone.listedEvent(for: "IdleChairGetUp") == "IdleChairGetUp")
    }
}
