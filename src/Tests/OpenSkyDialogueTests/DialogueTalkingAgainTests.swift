// Talking to a speaker again goes on from the response its last conversation opened
// with, while that response's timer runs. See docs/skyrim/dialogue/runtime.md#talking-again.

import Foundation
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
@testable import OpenSkyDialogueInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import Testing

@MainActor
struct DialogueTalkingAgainTests {
    private typealias Branches = DialogueBranchTests

    private var speaker: ReferenceKey {
        DialogueRuntimeFixture.speakerKey
    }

    /// Opens at 0 s on `pick` and asks at `seconds` whether talking again resumes.
    private func resumes(
        _ pick: FormID,
        after seconds: Double,
        onExclusiveTimer: Bool,
        invisibleContinue: Bool = false
    ) -> Bool {
        var memory = DialogueGreetingMemory()
        memory.opened(speaker, with: pick, now: 0, timers: .vanilla)
        return memory.resumes(
            speaker,
            pick: DialogueGreetingMemory.Pick(
                info: pick, onExclusiveTimer: onExclusiveTimer,
                invisibleContinue: invisibleContinue
            ),
            now: seconds
        )
    }

    /// A blocking greeting runs on the 2.5 s exclusive timer.
    @Test func aBlockingGreetingResumesForTheExclusiveTime() throws {
        let runtime = try Branches().runtime(withBlocking: true)
        let pick = try #require(runtime.greeting(for: speaker)).info
        let exclusive = runtime.usesExclusiveGreetingTimer(pick, speaker: speaker)
        #expect(exclusive)
        #expect(resumes(pick, after: 2, onExclusiveTimer: exclusive))
        #expect(!resumes(pick, after: 3, onExclusiveTimer: exclusive))
    }

    /// Only a line in the menu puts a speaker in its exclusive branch. The speaker then runs on
    /// the exclusive timer, and a response with flag 0x40 never resumes there.
    @Test func anExclusiveBranchResumesUnlessTheLineContinuesInvisibly() throws {
        let runtime = try Branches().runtime()
        let pick = FormID(Branches.info(Branches.exclusiveStart))
        try runtime.chooseInMenu(pick, speaker: speaker)
        #expect(runtime.greeting(for: speaker)?.info == pick)
        let exclusive = runtime.usesExclusiveGreetingTimer(pick, speaker: speaker)
        #expect(exclusive)
        #expect(resumes(pick, after: 2, onExclusiveTimer: exclusive))
        #expect(!resumes(pick, after: 2, onExclusiveTimer: exclusive, invisibleContinue: true))
    }

    /// Any other greeting runs on the 5 s greeting timer, where flag 0x40 changes nothing.
    @Test func anOrdinaryGreetingResumesForTheGreetingTime() throws {
        let runtime = try Branches().runtime()
        let pick = FormID(Branches.info(Branches.start))
        let exclusive = runtime.usesExclusiveGreetingTimer(pick, speaker: speaker)
        #expect(!exclusive)
        #expect(resumes(pick, after: 4, onExclusiveTimer: exclusive, invisibleContinue: true))
        #expect(!resumes(pick, after: 6, onExclusiveTimer: exclusive))
    }

    /// A pick that is not the stored response greets again.
    @Test func anotherPickDoesNotResume() {
        var memory = DialogueGreetingMemory()
        memory.opened(speaker, with: FormID(1), now: 0, timers: .vanilla)
        #expect(!memory.resumes(
            speaker, pick: DialogueGreetingMemory.Pick(info: FormID(2), onExclusiveTimer: false),
            now: 1
        ))
    }
}
