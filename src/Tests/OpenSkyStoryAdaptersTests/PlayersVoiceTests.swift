// The player's voice type (docs/skyrim/formats/actors.md#other-race-fields-in-the-game).

import Foundation
@testable import OpenSkyActorsInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyStoryAdapters
import Testing

@MainActor
struct PlayersVoiceTests {
    /// No default object is set here, as in the vanilla plugins.
    @Test(arguments: [(false, UInt32(0x500)), (true, 0x501)])
    func thePlayerHasTheVoiceOfItsRace(isFemale: Bool, voice: UInt32) throws {
        let host = StoryHost()
        let adapter = DialogueWorldAdapter(game: host, stage: nil)
        #expect(adapter.voiceType(of: .player) == nil, "no player yet")

        var voices = Data()
        voices.appendUInt32(0x500)
        voices.appendUInt32(0x501)
        let race = try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x13746, data: ESMFixture.field("VTCK", voices)
            )),
            localized: false
        )
        let records = FakeWorldRecords()
        records.actorValueBaselines = ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(actors: [:], leveledActors: [:]),
            races: [race.formID.rawValue: race]
        ))
        host.worldRecords = records
        host.fakeMenuWorld.playerIdentity = PlayerIdentityState(
            race: race.formID, isFemale: isFemale, name: "Prisoner"
        )
        #expect(adapter.voiceType(of: .player) == FormID(voice))
    }
}
