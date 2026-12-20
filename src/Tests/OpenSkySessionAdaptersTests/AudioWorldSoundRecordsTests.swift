// The records behind the world's own sounds: a placed light's `SNAM` and a water type's open
// sound. See docs/skyrim/formats/lighting.md and docs/skyrim/formats/water.md#water-sound.

import Foundation
import OpenSkyAudio
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct AudioWorldSoundRecordsTests {
    private let host = SessionHost()
    private static let sound: UInt32 = 0x0900

    private func adapter(records: [Data]) throws -> AudioWorldAdapter {
        let file = try ESMFixture.plugin(records: records)
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [("Base.esm", file)])
        return AudioWorldAdapter(game: host, stage: nil)
    }

    @Test func beforeArcheryStartsNoProjectileHasASound() throws {
        #expect(try adapter(records: []).projectileSoundSources().isEmpty)
    }

    private static func light(_ formID: UInt32, sound: UInt32?) -> Data {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("Light\(formID)"))
            + ESMFixture.field("DATA", Data(count: 48))
        if let sound {
            var value = Data()
            value.appendUInt32(sound)
            fields += ESMFixture.field("SNAM", value)
        }
        return ESMFixture.record("LIGH", formID: formID, data: fields)
    }

    private static func water(_ formID: UInt32, flags: UInt8) -> Data {
        var value = Data()
        value.appendUInt32(sound)
        return ESMFixture.record(
            "WATR", formID: formID,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Water\(formID)"))
                + ESMFixture.field("FNAM", Data([flags]))
                + ESMFixture.field("SNAM", value)
        )
    }

    private static func reference(_ formID: UInt32, base: UInt32) throws -> RuntimeReferenceEntry {
        var name = Data()
        name.appendUInt32(base)
        let fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        let record = try PlacedReference(
            record: ESMFixture.parseRecord(ESMFixture.record("REFR", formID: formID, data: fields))
        )
        return RuntimeReferenceEntry(
            key: .plugin(name: "Base.esm", objectID: formID), formID: FormID(formID),
            isPersistent: false, record: .reference(record)
        )
    }

    /// Only a light whose record names a sound plays one.
    @Test func onlyALightWithASoundIsGathered() throws {
        let audio = try adapter(records: [
            Self.light(0x0800, sound: Self.sound), Self.light(0x0801, sound: nil)
        ])
        let references = try RuntimeReferenceIndex(entries: [
            Self.reference(0x0A00, base: 0x0800), Self.reference(0x0A01, base: 0x0801)
        ])
        let cells = AudioWorldAdapter.CellLights(owner: audio)
        cells.attach(.interior(FormID(0x10)), references: references)
        let lights = try #require(audio.placedLights.byCell[.interior(FormID(0x10))])
        #expect(lights.map(\.entry.formID) == [FormID(0x0A00)])
        #expect(lights.map(\.sound) == [FormID(Self.sound)])
    }

    /// The `FNAM` 0x04 bit adds copy A of the open sound.
    @Test func aWaterTypeGivesItsOpenSoundAndCopyFlag() throws {
        let audio = try adapter(records: [
            Self.water(0x0700, flags: 0x04), Self.water(0x0701, flags: 0)
        ])
        let first = try #require(audio.openSound(ofWater: FormID(0x0700)))
        #expect(first.sound == FormID(Self.sound))
        #expect(first.hasFirstCopy)
        #expect(audio.openSound(ofWater: FormID(0x0701))?.hasFirstCopy == false)
        #expect(audio.openSound(ofWater: FormID(0x0799)) == nil)
    }

    /// The session reads the gathered lights each frame; a deleted one stays silent.
    @Test func theSessionGetsTheGatheredLightsThatAreNotDeleted() throws {
        let audio = try adapter(records: [])
        let entry = try Self.reference(0x0A00, base: 0x0800)
        audio.placedLights.byCell[.interior(FormID(0x10))] = [
            PlacedLightSound(entry: entry, sound: FormID(Self.sound))
        ]
        let state = WorldStateStore()
        host.fakeWorldState.resolvedStateResult = state.resolvedState(for: entry)
        let sources = AudioWorldAdapter.LightSoundSources(owner: audio).sources { _ in nil }
        #expect(sources.map(\.sound) == [FormID(Self.sound)])
        #expect(sources.map(\.key) == [entry.key])
        state.set(ReferenceDeletionState.deleted, for: entry.key)
        host.fakeWorldState.resolvedStateResult = state.resolvedState(for: entry)
        #expect(AudioWorldAdapter.LightSoundSources(owner: audio).sources { _ in nil }.isEmpty)
    }

    /// Ground under the water surface is wet; nothing loaded gives no frame.
    @Test func theWaterFrameReadsTheCellsUnderTheListener() throws {
        let audio = try adapter(records: [Self.water(0x0700, flags: 0x04)])
        var exterior: Bool? = true
        let reads = WaterSoundReads(
            isExterior: { exterior },
            waterType: { _ in FormID(0x0700) },
            surface: { _ in 10 },
            ground: { $0.x > 0 ? 20 : 5 }
        )
        let frame = try #require(audio.waterSoundFrame(listener: SIMD3(1, 2, 3), reads: reads))
        #expect(frame.isExterior)
        #expect(frame.water?.sound == FormID(Self.sound))
        #expect(frame.wetGround(SIMD2(-1, 0)) == 5)
        #expect(frame.wetGround(SIMD2(1, 0)) == nil)
        exterior = nil
        #expect(audio.waterSoundFrame(listener: .zero, reads: reads) == nil)
    }
}
