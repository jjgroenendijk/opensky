// The hand a hit frame names. See docs/skyrim/combat/hit-frames.md#blows.

@testable import OpenSkyBehavior
import Testing

struct HitFrameEventTests {
    @Test func onlyTheLeftPayloadNamesTheLeftHand() {
        #expect(HitFrameEvent("HitFrame")?.namesLeft == false)
        #expect(HitFrameEvent("HitFrame.Left")?.namesLeft == true)
        #expect(HitFrameEvent("HitFrame.left")?.namesLeft == true)
        #expect(HitFrameEvent("HitFrame.Right")?.namesLeft == false)
        #expect(HitFrameEvent("preHitFrame") == nil)
        #expect(HitFrameEvent("HitFrameLeft") == nil)
    }

    @Test func anAnnotationHeardTwiceIsOneHitFrame() {
        let hit = BehaviorEvent(id: 1, name: "HitFrame", payload: "Left")
        let step = BehaviorEvent(id: 2, name: "FootLeft", payload: "x")
        #expect(HitFrameEvent.heardNames([hit, step], unbound: ["HitFrame.Left", "a.b"])
            == ["HitFrame.Left", "FootLeft", "a.b"])
        #expect(HitFrameEvent.heardNames([], unbound: ["HitFrame.Left"]) == ["HitFrame.Left"])
        #expect(HitFrameEvent.heardNames([step], unbound: ["b"]) == ["FootLeft", "b"])
    }

    @Test func aScriptHearsThePlainNameToo() {
        #expect(HitFrameEvent.scriptNames(of: "HitFrame.Left") == ["HitFrame", "HitFrame.Left"])
        #expect(HitFrameEvent.scriptNames(of: "HitFrame") == ["HitFrame"])
        #expect(HitFrameEvent.scriptNames(of: "FootLeft") == ["FootLeft"])
    }

    @Test func anAnimationObjectKeepsItsEditorID() {
        let load = BehaviorEvent(id: 4, name: "AnimObjLoad", payload: "AnimObjectLute")
        #expect(HitFrameEvent.heardNames([load], unbound: []) == ["AnimObjLoad.AnimObjectLute"])
    }

    /// The payload names the dragon's node, so it must reach the grab.
    @Test func aGrabEventKeepsItsNode() {
        let grab = BehaviorEvent(id: 3, name: "FlightActionGrab", payload: "NPC RLegFoot")
        let heard = HitFrameEvent.heardNames([grab], unbound: [])
        #expect(heard == ["FlightActionGrab.NPC RLegFoot"])
        #expect(HitFrameEvent.scriptNames(of: heard[0]) == ["FlightActionGrab", heard[0]])
    }
}
