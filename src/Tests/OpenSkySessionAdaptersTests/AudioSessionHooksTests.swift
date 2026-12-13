// The streamer's sound events go to the directors the game holds, and the water reads ask
// the streamer's collision. Without directors or collision nothing plays and nothing reads.

import OpenSkyAudio
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct AudioSessionHooksTests {
    private let host = SessionHost()

    private static let door = PlacedInteraction(
        reference: FormID(0x10), base: FormID(0x11), position: .zero, name: "Door",
        action: .open, actionLabel: "Open", sounds: nil
    )

    @Test func withoutDirectorsTheEventsPlayNothing() {
        let sounds = AudioWorldAdapter.StreamerSounds(game: host)
        sounds.interaction(InteractionEvent(target: InteractionTarget(
            interaction: Self.door, hitPosition: .zero, distance: 1
        )))
        sounds.interactionAnimation(
            InteractionAnimationEvent(interaction: Self.door, phase: .motionStarted)
        )
        sounds.ambience(AmbienceContext(regions: [], acousticSpace: nil, isInterior: true))
        sounds.music(MusicContext(
            isInterior: true, cellMusicType: nil, regions: [], worldspaceMusicType: nil,
            cellIdentity: 1
        ))
        #expect(!sounds.isAcousticSpace(0x20))
        #expect(host.fakeAudio.soundDirector == nil)
    }

    @Test func theLocationMusicTypeComesFromTheRuntimeState() {
        let sounds = AudioWorldAdapter.StreamerSounds(game: host)
        let key = CellLocationKey(
            location: .interior(FormID(0x50)), locationLink: nil, ownerPluginName: nil,
            worldspace: nil
        )
        #expect(sounds.locationMusicType(of: key) == nil)
        #expect(host.fakeRuntimeStateWorld.locationMusicTypeCalls == [key])
    }

    @Test func withoutCollisionTheWaterReadsFindNothing() {
        let reads = AudioWorldAdapter.StreamerSounds.waterReads(
            isExterior: { true }, collision: { nil }
        )
        #expect(reads.isExterior() == true)
        #expect(reads.waterType(.zero) == nil)
        #expect(reads.surface(.zero) == nil)
        #expect(reads.ground(.zero) == nil)
    }
}
