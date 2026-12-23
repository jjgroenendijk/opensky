// What an actor's last line leaves for the dialogue line functions.

import OpenSkyDialogueInterface
@testable import OpenSkyFormatsESM
import Testing

struct ActorSpeechMemoryTests {
    private static let farmer = ReferenceKey.plugin(name: "test.esm", objectID: 0x100)

    private static func response(
        _ emotion: TopicInfo.ResponseEmotion, value: UInt32, isUsed: Bool = true
    ) -> TopicInfo.Response {
        TopicInfo.Response(
            emotion: emotion, emotionValue: value, number: 1, sound: nil,
            usesEmotionAnimation: isUsed
        )
    }

    private static func memory(greetsPlayer: Bool = true) -> ActorSpeechMemory {
        var memory = ActorSpeechMemory()
        memory.note(
            [response(.anger, value: 50), response(.happy, value: 20, isUsed: false)],
            by: farmer, greetsPlayer: greetsPlayer
        )
        return memory
    }

    @Test func eachResponseGivesItsOwnEmotionAndAnUnusedOneGivesMinusOne() {
        let memory = Self.memory()
        let first = memory.facts(of: Self.farmer, saying: 0, isTalking: true)
        #expect(first.isTalking && first.greetsPlayer)
        #expect(first.emotion == Int(TopicInfo.ResponseEmotion.anger.rawValue) && first
            .emotionValue == 50)
        let second = memory.facts(of: Self.farmer, saying: 1, isTalking: true)
        #expect(second.emotion == -1 && second.emotionValue == 20)
    }

    @Test func aFinishedLineKeepsItsLastEmotionAndGreetsNobody() {
        let after = Self.memory().facts(of: Self.farmer, saying: nil, isTalking: false)
        #expect(!after.isTalking && !after.greetsPlayer)
        #expect(after.emotion == -1 && after.emotionValue == 20)
        let toOthers = Self.memory(greetsPlayer: false)
            .facts(of: Self.farmer, saying: 0, isTalking: true)
        #expect(toOthers.isTalking && !toOthers.greetsPlayer)
    }

    @Test func theEndOfAConversationMakesTheSpeakerNeutral() {
        var memory = Self.memory()
        #expect(memory.speakers == [Self.farmer])
        memory.conversationEnded(with: Self.farmer)
        #expect(memory.speakers.isEmpty)
        #expect(memory.facts(of: Self.farmer, saying: 0, isTalking: false) == ActorSpeechFacts())
    }
}
