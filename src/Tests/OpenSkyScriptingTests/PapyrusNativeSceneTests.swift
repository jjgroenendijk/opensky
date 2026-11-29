// `GetCurrentScene` asks the story bridge which scene holds the reference.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

private final class FakeStoryBridge: PapyrusStoryBridge {
    var scenes: [ReferenceKey: FormID] = [:]

    func sendStoryEvent(_ event: StoryEventData) -> Bool {
        false
    }

    func startScene(_ scene: FormID, force: Bool) -> Bool {
        false
    }

    var said: [(topic: FormID, speaker: ReferenceKey)] = []

    func say(topic: FormID, speaker: ReferenceKey, speakAs: ReferenceKey?) -> Bool {
        said.append((topic, speaker))
        return true
    }

    func stopScene(_ scene: FormID) {}

    func isScenePlaying(_ scene: FormID) -> Bool {
        false
    }

    func currentScene(of reference: ReferenceKey) -> FormID? {
        scenes[reference]
    }
}

@MainActor
struct PapyrusNativeSceneTests {
    @Test func currentSceneNamesTheSceneThatHoldsTheReference() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let read = { fixture.call("GetCurrentScene", returnType: .object("Scene")) }
        guard case .failed = read() else {
            Issue.record("GetCurrentScene answered without the scene runtime")
            return
        }

        let story = FakeStoryBridge()
        fixture.session.bridge.ports.story = story
        #expect(read() == .returned(.none))
        story.scenes[fixture.key] = FormID(PapyrusNativeReferenceFixture.doorID)
        #expect(read() == .returned(.object(fixture.handle(PapyrusNativeReferenceFixture.doorID))))
    }

    @Test func sayHandsTheTopicToTheStoryBridge() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let story = FakeStoryBridge()
        fixture.session.bridge.ports.story = story
        let topic = PapyrusValue.object(fixture.handle(PapyrusNativeReferenceFixture.doorID))
        #expect(fixture.call("Say", arguments: [topic, .none, .boolean(false)]) == .returned(.none))
        #expect(story.said.map(\.speaker) == [fixture.key])
        #expect(story.said.map(\.topic) == [FormID(PapyrusNativeReferenceFixture.doorID)])

        #expect(fixture.call("Say", arguments: [.none, .none, .boolean(false)]) == .returned(.none))
        #expect(story.said.count == 1)
    }
}
