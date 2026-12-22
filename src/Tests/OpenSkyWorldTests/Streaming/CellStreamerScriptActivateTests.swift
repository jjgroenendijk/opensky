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
        streamer.activationGate.refusesPress = { _, defaultOnly in !defaultOnly }
        #expect(!streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
        streamer.residents.activate(target)
        #expect(events.isEmpty)
        #expect(streamer.residents.scriptActivate(target, defaultProcessingOnly: true))
        #expect(events == [true])
    }

    /// The perk choice menu belongs to the use key alone.
    @Test func aRefusedTargetAnswersFalseAndAScriptGetsNoPerkChoices() {
        var asked = 0
        streamer.activationGate.perkChoices = { _ in
            asked += 1
            return true
        }
        #expect(streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
        #expect(asked == 0)
        streamer.activationGate.register(.lock) { _ in .locked(level: 25, key: nil) }
        #expect(!streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
    }

    @Test func aDoorThatLeadsNowhereStillWentThrough() {
        #expect(streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
    }

    /// Furniture with no free place shows its message, and `Activate` answers true.
    @Test func furnitureThatRefusesWithAMessageAnswersTrue() {
        streamer.activationGate.register(.notice) { _ in .notice("Someone else is using this.") }
        let seat = InteractionTarget(
            interaction: CellStreamerFixture.interaction(
                reference: 0x11, position: .zero, action: .use
            ),
            hitPosition: .zero, distance: 0
        )
        #expect(streamer.residents.scriptActivate(seat, defaultProcessingOnly: false))
        #expect(!streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
    }
}
