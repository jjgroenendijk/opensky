// A script's `Activate` for the player runs the use-key path and says whether it went
// through.

import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyWorld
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
        streamer.activationGate.registerActivation { _, defaultOnly in
            defaultOnly ? nil : .blocked
        }
        #expect(!streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
        streamer.residents.activate(target)
        #expect(events.isEmpty)
        #expect(streamer.residents.scriptActivate(target, defaultProcessingOnly: true))
        #expect(events == [true])
    }

    /// Only the use key reports a failed press, not a script.
    @Test func aPressWithoutATargetFails() {
        var failures: [ActivationRefusal?] = []
        streamer.activationGate.onFailedPress = { failures.append($0?.refusal) }
        streamer.residents.activateInteractionTarget()
        #expect(failures == [nil])

        streamer.activationGate.register(.lock) { _ in .locked(level: 25, key: nil) }
        streamer.residents.activate(target)
        #expect(failures.count == 1)
        CellStreamer.Activation(streamer: streamer, isPress: true).activate(target)
        #expect(failures == [nil, .locked(level: 25, key: nil)])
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

    /// The player's key opens the lock, and a new, normal activation follows.
    @Test func anOpenedLockStartsTheActivationAgainWithoutTheFlag() {
        var isLocked = true
        var refusals: [Bool] = []
        var events: [Bool] = []
        streamer.activationGate.register(.lock) { _ in
            defer { isLocked = false }
            return isLocked ? .unlocked : nil
        }
        streamer.activationGate.refusals.register(.scripts) {
            refusals.append($0.defaultProcessingOnly)
        }
        streamer.events.onInteraction.register(.scripts) {
            events.append($0.defaultProcessingOnly)
        }
        #expect(streamer.residents.scriptActivate(target, defaultProcessingOnly: true))
        #expect(refusals == [true])
        #expect(events == [false])
    }

    @Test func aDoorThatLeadsNowhereStillWentThrough() {
        #expect(streamer.residents.scriptActivate(target, defaultProcessingOnly: false))
    }

    /// Furniture with no free place shows its message, and `Activate` answers true.
    @Test func furnitureThatRefusesWithAMessageAnswersTrue() {
        streamer.activationGate.register(.ownUse) { _ in .notice("Someone else is using this.") }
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
