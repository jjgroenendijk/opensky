// What a package reads of the world through the AI adapters: its condition context, a sandbox
// seat, a ray, and the line it says.

@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIWorldReadsTests {
    private static let actor = PackageRuntimeFixture.key(0x20)
    private static let chair = PackageRuntimeFixture.key(0x30)
    private static let topic = FormID(0x100)
    private static let line = FormID(0x201)

    private let host = AIHost()
    private let adapter: AIWorldAdapter

    init() {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    @Test func theContextOfAPackageHoldsTheClockItIsAskedFor() {
        host.fakeRuntimeState.globalResolutionResult = .empty
        host.fakePerception.perceptionResolutionResult = .empty
        host.fakeWorldState.derivedResult = ReferenceEnableResolution.empty
        let context = adapter.worlds.packageConditionContext(clock: GameClock(hour: 9))
        #expect(context.clock?.hourOfDay == 9)
        #expect(host.fakeRuntimeStateWorld.addLiveSeamsCalls.count == 1)
    }

    @Test func aSandboxSeatIsReadFromTheFurniture() {
        let seat = PackageSeat(
            furniture: Self.chair, index: 2,
            seat: FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
        )
        host.fakeFurniture.sandboxSeatResult = seat
        let found = adapter.worlds.packageSandboxSeat(for: Self.actor, in: Self.chair, index: 2)
        #expect(found == seat)
        #expect(host.fakeFurniture.sandboxSeatCalls.map(\.index) == [2])
    }

    @Test func aRayAndAnActorAreReadFromTheLoadedCells() throws {
        let ray = try #require(InteractionRay(origin: .zero, direction: SIMD3(0, 100, 0)))
        #expect(adapter.worlds.nearestCollisionHit(ray: ray) == nil)
        #expect(adapter.worlds.residentActor(for: FormID(0x20)) == nil)
    }

    private func answer(with lines: [FormID]) throws -> FakeDialogueRuntimePort {
        let offers = lines.map {
            DialogueTopicOffer(topic: Self.topic, info: $0, considered: [])
        }
        let selection = DialogueSelection(offers: offers, rejected: [], tally: ConditionTally())
        let runtime = FakeDialogueRuntimePort()
        runtime.topicsLinkedSpeakerResult = selection
        runtime.chooseResult = DialogueChoice(
            next: selection, endsConversation: false, dispatchedFragments: [], unrunFragmentCount: 0
        )
        let records = DialogueFixture.topicRecord(
            formID: Self.topic.rawValue,
            fields: DialogueFixture.editorID("Greeting") + DialogueFixture.topicData()
        ) + DialogueFixture.topicChildren(
            parent: Self.topic.rawValue,
            infos: DialogueFixture.infoRecord(
                formID: Self.line.rawValue,
                fields: DialogueFixture.infoData() + DialogueFixture.response(number: 1)
            )
        )
        runtime.dialogueValue = try DialogueStore(
            file: ESMFile(data: DialogueFixture.plugin(dialogueChildren: records)),
            pluginName: "Base.esm"
        )
        host.fakeDialogue.runtime = runtime
        return runtime
    }

    /// Without a voice the scripts of the line run at once.
    @Test func anUnloadedSpeakerRunsItsLineWithoutAVoice() throws {
        let runtime = try answer(with: [Self.line])
        adapter.worlds.sayOffscreen(Self.topic, speaker: Self.actor)
        #expect(runtime.chooseCalls.map(\.id) == [Self.line])
        #expect(host.fakeStoryWorld.speakCalls.isEmpty)

        let result = adapter.worlds.packageAction(
            .say(topic: Self.topic, to: Self.chair), actor: Self.actor
        )
        #expect(result == .lasts(seconds: PackageActionResult.unvoicedLineSeconds))
        #expect(runtime.pickCalls.map(\.id) == [Self.line])
        #expect(runtime.chooseCalls.count == 1, "its scripts follow the voice")
        #expect(host.fakeStoryWorld.speakCalls.map(\.id) == [Self.line])
    }

    @Test func aTopicWithoutALineSaysNothing() throws {
        let runtime = try answer(with: [])
        adapter.worlds.sayOffscreen(Self.topic, speaker: Self.actor)
        #expect(runtime.chooseCalls.isEmpty)
    }
}
