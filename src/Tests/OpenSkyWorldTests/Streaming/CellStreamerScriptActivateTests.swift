// A script's `Activate` for the player runs the use-key path and says whether it went
// through. A blocked target ends the press before any check.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct CellStreamerScriptActivateTests {
    private let streamer = CellStreamerFixture.makeStreamer(runner: ManualCellBuildRunner())
    private let target = InteractionTarget(
        interaction: CellStreamerFixture.interaction(reference: 0x10, position: .zero),
        hitPosition: .zero, distance: 0
    )

    @Test func aBlockedTargetEndsThePressUnlessOnlyTheDefaultRuns() {
        var events: [Bool] = []
        streamer.events.onInteraction.register(.scripts) {
            events.append($0.defaultProcessingOnly)
        }
        streamer.activationGate.blocked = { _ in true }
        #expect(!streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
        streamer.residents.activate(target)
        #expect(events.isEmpty)
        #expect(streamer.residents.scriptActivate(target, defaultProcessingOnly: true))
        #expect(events == [true])
    }

    @Test func aRefusedTargetAnswersFalseAndPerkChoicesAnswerTrue() {
        streamer.activationGate.perkChoices = { _ in true }
        #expect(streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
        streamer.activationGate.register(.lock) { _ in .locked(level: 25, key: nil) }
        #expect(!streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
    }

    @Test func aDoorThatLeadsNowhereStillWentThrough() {
        #expect(streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
    }
}
