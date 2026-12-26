// Clip annotation text to animation object event. The editor IDs are invented.

import Foundation
@testable import OpenSkyBehavior
import Testing

struct AnimationObjectEventTests {
    @Test func loadAndDrawNameTheirObject() {
        #expect(AnimationObjectEvent.parse("AnimObjLoad.TestKey") == .load(editorID: "TestKey"))
        #expect(AnimationObjectEvent.parse("animObjDraw.TestKey") == .draw(editorID: "TestKey"))
    }

    @Test func otherAnnotationsAreNotObjectEvents() {
        #expect(AnimationObjectEvent.parse("AnimObjDraw.") == nil)
        #expect(AnimationObjectEvent.parse("AnimObjectUnequip") == nil)
        #expect(AnimationObjectEvent.parse("SoundPlay.TestKey") == nil)
    }

    @Test func anEventWritesItsPayloadAfterADot() {
        #expect(AnimationObjectEvent.load(editorID: "TestKey").text == "AnimObjLoad.TestKey")
        #expect(AnimationObjectEvent.draw(editorID: "TestKey").text == "AnimObjDraw.TestKey")
        #expect(BehaviorEvent(id: 1, name: "AnimObjDraw", payload: "TestKey").text
            == "AnimObjDraw.TestKey")
        #expect(BehaviorEvent(id: 1, name: "HitFrame").text == "HitFrame")
        #expect(BehaviorEvent(id: 1, payload: "TestKey").text == nil)
    }
}
