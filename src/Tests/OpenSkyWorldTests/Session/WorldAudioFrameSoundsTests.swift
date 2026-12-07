// The sounds the director keeps in line with the world each frame: placed references'
// sounds and the water ambience. See docs/formats/lighting.md and
// docs/formats/water.md#water-sound.

@testable import OpenSkyAudio
@testable import OpenSkyFormatsESM
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import simd
import Testing

@MainActor
struct WorldAudioFrameSoundsTests {
    private typealias Fixture = WorldAudioDirectorFixture

    /// A light's sound starts once where the light stands and fades out when the light
    /// goes (docs/formats/lighting.md).
    @Test func aPlacedSoundStartsOnceAndFadesOutWhenItsLightGoes() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/fire.xwm"], loops: true
            )
        )
        let light = PlacedSoundSource(
            key: .generated(1), sound: FormID(0xBBB), position: SIMD3(5, 0, 0)
        )
        director.updatePlacedSounds([light])
        director.updatePlacedSounds([light])
        #expect(director.placedSounds == [.generated(1): FormID(0xBBB)])
        #expect(engine.sources.count == 1)
        #expect(engine.sources.first?.loops == true)
        director.updatePlacedSounds([])
        #expect(director.placedSounds.isEmpty)
    }

    /// The water sound plays one copy at its share of 16 wet points, and fades out
    /// indoors (docs/formats/water.md#water-sound).
    @Test func theWaterSoundFollowsTheWetPointsAndFadesOutIndoors() throws {
        let engine = try Fixture.makeRunningEngine()
        let director = Fixture.makeDirector(
            engine: engine,
            soundStore: Fixture.makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["fx/river.xwm"], loops: true
            )
        )
        director.soundRadius = { _ in 4000 }
        var frame = WaterSoundFrame(
            listener: .zero, isExterior: true, water: (FormID(0xBBB), false),
            wetGround: { _ in 0 }
        )
        // The grid's first points lie outside the reach; a full pass finds wet ones.
        for _ in 0 ..< 64 {
            director.updateWaterSound(frame, deltaTime: 1 / 60)
        }
        let ids = director.waterSourceIDs
        #expect(ids.count == 1)
        for _ in 0 ..< 300 {
            director.updateWaterSound(frame, deltaTime: 1 / 60)
        }
        #expect(director.waterSourceIDs == ids)
        frame.isExterior = false
        director.updateWaterSound(frame, deltaTime: 1 / 60)
        #expect(director.waterSourceIDs.isEmpty)
    }
}
