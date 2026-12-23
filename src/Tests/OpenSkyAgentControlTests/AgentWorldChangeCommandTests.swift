// The debug commands that change the world as a script would, and `state music`, as a
// script types them.

import Foundation
import OpenSkyAgentControl
import Testing

struct AgentWorldChangeCommandTests {
    private func parse(_ words: [String]) throws -> AgentDebugCommand {
        let request = try AgentCommandLine.request(["debug"] + words)
        return try AgentDebugCommand.parse(
            words[0], AgentArguments(command: "debug.\(words[0])", values: request.args)
        )
    }

    @Test func aModifierTakesItsStrengthFadeAndHold() throws {
        #expect(try parse(["imod", "1A2B", "--strength", "0.5", "--fade", "2", "--crossfade"])
            == .world(.imageSpaceModifier(AgentModifierRequest(
                modifier: "1A2B", strength: 0.5, fadeSeconds: 2, crossFade: true, remove: false
            ))))
        #expect(try parse(["imod", "1A2B", "--off"])
            == .world(.imageSpaceModifier(AgentModifierRequest(
                modifier: "1A2B", strength: 1, fadeSeconds: 0, crossFade: false, remove: true
            ))))
        #expect(throws: (any Error).self) { try parse(["imod", "1A2B", "--fade", "-1"]) }
    }

    @Test func spellsCastsAndEnableStateNameTheirForms() throws {
        #expect(try parse(["cast", "12FCD", "--target", "1A2B"])
            == .world(.cast(spell: "12FCD", caster: "player", target: "1A2B")))
        #expect(try parse(["spell", "12FCD", "off"])
            == .world(.spell(spell: "12FCD", reference: "player", known: false)))
        #expect(try parse(["equipspell", "12FCD", "--hand", "both"]) == .world(.equipSpell(
            spell: "12FCD", reference: "player", hands: ["left", "right"], equipped: true
        )))
        #expect(try parse(["equipspell", "12FCD", "--off"]) == .world(.equipSpell(
            spell: "12FCD", reference: "player", hands: ["right"], equipped: false
        )))
        #expect(throws: (any Error).self) { try parse(["equipspell", "12FCD", "--hand", "x"]) }
        #expect(try parse(["shout", "13E09"]) == .world(.shout(shout: "13E09", words: 3)))
        #expect(try parse(["shout", "13E09", "--words", "1"])
            == .world(.shout(shout: "13E09", words: 1)))
        #expect(throws: (any Error).self) { try parse(["shout", "13E09", "--words", "4"]) }
        #expect(try parse(["disable", "1A2B"]) == .world(.enable(
            reference: "1A2B",
            enabled: false
        )))
        #expect(try parse(["enable", "1A2B"]) == .world(.enable(reference: "1A2B", enabled: true)))
        #expect(try parse(["release", "7"]) == .world(.release(sound: 7)))
        #expect(try parse(["grab", "1A2B"]) == .world(.grab(reference: "1A2B")))
        #expect(try parse(["grab"]) == .world(.grab(reference: nil)))
        #expect(try parse(["delete", "1A2B"]) == .world(.delete(reference: "1A2B")))
        #expect(try parse(["lock", "1A2B"]) == .world(.lock(reference: "1A2B", locked: true)))
        #expect(try parse(["lock", "1A2B", "off"])
            == .world(.lock(reference: "1A2B", locked: false)))
        #expect(try parse(["activate", "1A2B"])
            == .world(.activate(reference: "1A2B", activator: "player")))
        #expect(try parse(["activate", "1A2B", "--by", "3C4D"])
            == .world(.activate(reference: "1A2B", activator: "3C4D")))
    }

    @Test func decalsAndSpawnsHaveDefaults() throws {
        #expect(try parse(["decal", "target"]) == .world(.decal(reference: "target", height: 100)))
        #expect(try parse(["spawn", "1A2B"]) == .world(.spawn(base: "1A2B", anchor: "player")))
        #expect(try parse(["damage", "1A2B", "25"])
            == .world(.damage(reference: "1A2B", amount: 25)))
        #expect(try parse(["spawn", "1A2B", "--at", "target"])
            == .world(.spawn(base: "1A2B", anchor: "target")))
        #expect(throws: (any Error).self) { try parse(["decal", "target", "--height", "-5"]) }
        #expect(try parse(["detectionevent", "50"]) == .world(.detectionEvent(level: 50)))
        #expect(throws: (any Error).self) { try parse(["detectionevent", "-1"]) }
        #expect(try parse(["complexscene", "0"]) == .world(.complexScene(argument: 0)))
    }

    @Test func aCombatStyleIsSetOrRemoved() throws {
        #expect(try parse(["combatstyle", "1A2B", "3BE1B"])
            == .world(.combatStyle(reference: "1A2B", style: "3BE1B")))
        #expect(try parse(["combatstyle", "1A2B"])
            == .world(.combatStyle(reference: "1A2B", style: nil)))
    }

    @Test func anImpactPicksStraightDownByDefault() throws {
        #expect(try parse(["impact", "player", "1A2B"]) == .world(.impact(
            reference: "player", impacts: "1A2B", node: "", direction: SIMD3(0, 0, -1), length: 512
        )))
        #expect(try parse([
            "impact", "player", "1A2B", "--node", "NPC Head [Head]",
            "--dx", "1", "--dy", "0", "--dz", "0", "--length", "64"
        ]) == .world(.impact(
            reference: "player", impacts: "1A2B", node: "NPC Head [Head]",
            direction: SIMD3(1, 0, 0), length: 64
        )))
        #expect(throws: (any Error).self) {
            try parse(["impact", "player", "1A2B", "--dz", "0"])
        }
        #expect(throws: (any Error).self) {
            try parse(["impact", "player", "1A2B", "--length", "0"])
        }
    }

    @Test func aConditionReadNamesItsFunctionReferenceAndParameter() throws {
        let request = try AgentCommandLine.request(
            [
                "state", "condition", "GetLocked", "--ref", "1A2B", "--param", "3C",
                "--param2", "90", "--target", "player"
            ]
        )
        let args = AgentArguments(command: "state.condition", values: request.args)
        #expect(try AgentStateQuery.parse("condition", args)
            == .condition(AgentConditionProbe(
                function: "GetLocked", reference: "1A2B", parameter: "3C", parameter2: "90",
                target: "player"
            )))
        let bare = AgentArguments(command: "state.condition", values: ["function": "GetLocked"])
        #expect(try AgentStateQuery.parse("condition", bare)
            == .condition(AgentConditionProbe(function: "GetLocked")))
    }

    @Test func musicIsAStateRead() throws {
        let args = AgentArguments(command: "state.music", values: [:])
        #expect(try AgentStateQuery.parse("music", args) == .music)
    }

    @Test func speechIsAStateRead() throws {
        let args = AgentArguments(command: "state.speech", values: [:])
        #expect(try AgentStateQuery.parse("speech", args) == .speech)
    }
}
