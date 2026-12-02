// A resident talking activator gives its voice type to the line it says.

@testable import OpenSkyCells
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
@testable import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

private typealias Fixture = CellStreamerFixture

@MainActor
struct CellStreamerVoiceTypeTests {
    @Test func aResidentTalkingActivatorGivesItsVoiceType() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        let talker = PlacedInteraction(
            reference: FormID(0x30), base: FormID(0x31), position: Fixture.center,
            name: "Door", action: .talk, actionLabel: "Talk to", sounds: nil,
            voiceType: FormID(0x40)
        )
        runner.complete(Fixture.coordinate(0, 0), with: .success(Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)), interactions: [FormID(0x30): talker]
        )))
        streamer.update(cameraPosition: Fixture.center)

        #expect(streamer.residents.interactionVoiceType(reference: FormID(0x30)) == FormID(0x40))
        #expect(streamer.residents.interactionVoiceType(reference: FormID(0x99)) == nil)
    }
}
