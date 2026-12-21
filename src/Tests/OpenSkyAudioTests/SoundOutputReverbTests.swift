// Output models and reverb over synthetic SOPM and REVB records: the distance
// curve, the routing rule, the reverb mapping, and the crossfade ramp.

import Foundation
@testable import OpenSkyAudio
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import Testing

struct SoundOutputReverbTests {
    private typealias Fixture = ESMFixture

    static func outputModel(
        type: UInt32,
        flags: UInt8,
        send: UInt8 = 25
    ) throws -> SoundOutputModel {
        try SoundOutputModel(record: Fixture.record("SOPM", fields: [
            ("EDID", Fixture.zstring("SOMTest")),
            ("NAM1", Fixture.u8(flags, 0, 0, send)),
            ("MNAM", Fixture.u32(type)),
            (
                "ANAM",
                Fixture.u32(0) + Fixture.f32(100, 500) + Fixture.u8(100, 50, 20, 5, 0) + Fixture.u8(
                    0,
                    0,
                    0
                )
            )
        ]))
    }

    static func reverb(decay: UInt16, room: Int8, amplitude: Int8) throws -> ReverbParameters {
        try ReverbParameters(record: Fixture.record("REVB", fields: [
            ("EDID", Fixture.zstring("DungeonHall")),
            (
                "DATA",
                Fixture.u16(decay, 5000)
                    + Fixture.u8(
                        UInt8(bitPattern: room),
                        0,
                        0,
                        UInt8(bitPattern: amplitude),
                        80,
                        20,
                        40,
                        100,
                        100,
                        0
                    )
            )
        ]))
    }

    @Test func theCurveIsFlatInsideTheMinimumAndLinearBetweenPoints() throws {
        let curve =
            try #require(try AttenuationCurve(Self.outputModel(type: 0, flags: 1).attenuation))
        #expect(curve.gain(atDistance: 50) == 1)
        #expect(curve.gain(atDistance: 200) == 0.5)
        #expect(abs(curve.gain(atDistance: 250) - 0.35) < 0.0001)
        #expect(curve.gain(atDistance: 900) == 0)
    }

    @Test func typeOneRoutesFlatAndTheFlagEnablesTheCurve() throws {
        let flat = try OutputModelProfile(model: Self.outputModel(type: 1, flags: 0))
        #expect(flat.routing == .nonPositional)
        #expect(flat.attenuation == nil)
        #expect(flat.reverbSend == 0.25)
        let spatial = try OutputModelProfile(model: Self.outputModel(type: 0, flags: 1))
        #expect(spatial.routing == .positional)
        #expect(spatial.attenuation != nil)
    }

    @Test func withoutAModelTheChannelCountDecides() {
        #expect(AudioRoutingDecision.routing(profile: nil, channelCount: 1) == .positional)
        #expect(AudioRoutingDecision.routing(profile: nil, channelCount: 2) == .nonPositional)
        #expect(AudioRoutingDecision.routing(profile: nil, channelCount: nil) == .positional)
    }

    @Test func aDungeonReverbMapsToARoomAndAWetLevel() throws {
        let setting = try ReverbSetting(record: Self.reverb(decay: 2500, room: -6, amplitude: 10))
        #expect(setting.room == .mediumHall)
        #expect(setting.level == 4)
        #expect(setting.source == "DungeonHall")
    }

    @Test func aSilentOrZeroDecayRecordSwitchesReverbOff() throws {
        #expect(ReverbSetting(record: nil).isOff)
        #expect(try ReverbSetting(record: Self.reverb(decay: 0, room: -6, amplitude: 0)).isOff)
        #expect(try ReverbSetting(record: Self.reverb(decay: 1000, room: -100, amplitude: 0)).isOff)
    }

    @Test func theRoomFollowsTheDecayFloors() {
        #expect(ReverbRoom.nearest(decayMilliseconds: 193) == .smallRoom)
        #expect(ReverbRoom.nearest(decayMilliseconds: 999) == .mediumRoom)
        #expect(ReverbRoom.nearest(decayMilliseconds: 3987) == .cathedral)
    }

    @Test(arguments: [Float(-20), 0, 30])
    func aChangeTakesHalfASecondWhateverTheLevel(level: Float) {
        var ramp = ReverbRamp()
        ramp.setTarget(ReverbSetting(room: .largeRoom, level: level, source: "A"))
        #expect(ramp.room == .largeRoom)
        ramp.advance(0.25)
        #expect(abs(ramp.level - (level - 40) / 2) < 0.001)
        ramp.advance(0.25)
        #expect(ramp.level == level)
        ramp.setTarget(.off)
        ramp.advance(0.25)
        #expect(ramp.room == .largeRoom)
        ramp.advance(0.25)
        #expect(ramp.room == nil)
        #expect(ramp.level == -40)
        let changed = ramp.advance(0.25)
        #expect(!changed)
    }

    @Test func aChangeOfRoomSwapsThePresetHalfWayThroughTheSameTime() {
        var ramp = ReverbRamp()
        ramp.setTarget(ReverbSetting(room: .largeRoom, level: 0, source: "A"))
        ramp.advance(2)
        let next = ReverbSetting(room: .cathedral, level: 10, source: "B")
        ramp.setTarget(next)
        ramp.advance(0.125)
        #expect(ramp.room == .largeRoom)
        #expect(ramp.level == -20)
        ramp.setTarget(next)
        ramp.advance(0.125)
        #expect(ramp.room == .cathedral)
        #expect(ramp.level == -40)
        ramp.advance(0.25)
        #expect(ramp.level == 10)
    }

    @Test func theOverrideHoldsTheAppliedLevel() {
        var ramp = ReverbRamp()
        ramp.wetOverride = 12
        #expect(ramp.appliedLevel == 12)
        ramp.wetOverride = 100
        #expect(ramp.appliedLevel == 40)
    }

    @Test func theReadoutNamesTheRecordAndTheMapping() throws {
        let record = try Self.reverb(decay: 2500, room: -6, amplitude: 10)
        var ramp = ReverbRamp()
        ramp.setTarget(ReverbSetting(record: record))
        let text = ReverbReadout.text(record: record, ramp: ramp)
        #expect(text.contains("Record: DungeonHall, decay 2500 ms, room -6 dB, reverb 10 dB"))
        #expect(text.contains("Maps to: mediumHall, wet 4.0 dB"))
    }

    @Test func aSpeakerMatrixFoldsToTwoSpeakers() throws {
        let surround: [UInt8] = [100, 0, 0, 0, 100, 0, 100, 0]
        let right: [UInt8] = [0, 100, 0, 0, 0, 100, 0, 100]
        let centre = try #require(SpeakerFold(matrix: [
            [0, 0, 100, 0, 0, 0, 0, 0],
            surround,
            right
        ]))
        #expect(abs(centre.gain - Float(0.5).squareRoot()) < 1e-5)
        #expect(centre.pan == 0)
        let leftOnly = try #require(SpeakerFold(matrix: [
            [80, 0, 0, 0, 0, 0, 0, 0],
            surround,
            right
        ]))
        #expect(abs(leftOnly.gain - 0.8) < 1e-5)
        #expect(leftOnly.pan == -1)
        #expect(SpeakerFold(matrix: []) == nil)
    }

    /// The four vanilla models with old fields: FNAM attenuates, SNAM holds the stereo
    /// rows (docs/skyrim/formats/sound-output-reverb.md#sopm).
    @Test func oldFieldsSetTheFlagsReverbAndStereoRows() throws {
        let left: [UInt8] = [100, 0, 0, 0, 100, 0, 100, 0]
        let right: [UInt8] = [0, 100, 0, 0, 0, 100, 0, 100]
        let model = try SoundOutputModel(record: Fixture.record("SOPM", fields: [
            ("FNAM", Fixture.u32(1)), ("MNAM", Fixture.u32(1)), ("CNAM", Fixture.u32(2)),
            ("SNAM", Data(left + right)),
            ("ANAM", Fixture.u32(0) + Fixture.f32(200, 5000) + Fixture.u8(100, 75, 50, 25, 0, 0))
        ]))
        #expect(model.flags == 1)
        #expect(model.reverbSendPercent == 50)
        #expect(model.channelMatrix == [SoundOutputModel.defaultMatrix[0], left, right])
        #expect(model.skipped.isEmpty)
        let profile = OutputModelProfile(model: model)
        #expect(profile.attenuation != nil)
        #expect(profile.reverbSend == 0.5)
        #expect(profile.playing(channelCount: 1).speakers?.gain == 1)
        #expect(profile.playing(channelCount: 2).speakers?.pan == 0)
        #expect(profile.playing(channelCount: 6).speakers == .silent)
    }

    @Test func oneSNAMRowFillsMonoAndOtherCountsKeepTheDefaults() throws {
        func matrix(_ snam: Data) throws -> [[UInt8]] {
            try SoundOutputModel(record: Fixture.record("SOPM", fields: [("SNAM", snam)]))
                .channelMatrix
        }
        let row: [UInt8] = [0, 100, 0, 0, 0, 0, 0, 0]
        let defaults = SoundOutputModel.defaultMatrix
        #expect(try matrix(Data(row)) == [row, defaults[1], defaults[2]])
        #expect(try matrix(Data(row + row + row)) == defaults)
        #expect(try matrix(Data(count: 7)).isEmpty)
    }

    @Test func theLaterOfTheOldAndNewFieldsWins() throws {
        let onam = Data(repeating: 10, count: 24)
        let model = try SoundOutputModel(record: Fixture.record("SOPM", fields: [
            ("NAM1", Fixture.u8(2, 0, 0, 30)), ("FNAM", Fixture.u32(1)),
            ("ONAM", onam), ("SNAM", Data(count: 24))
        ]))
        #expect(model.flags == 1)
        #expect(model.reverbSendPercent == 50)
        #expect(model.channelMatrix == SoundOutputModel.defaultMatrix)
        #expect(model.type == 0)
        let newer = try SoundOutputModel(record: Fixture.record("SOPM", fields: [
            ("FNAM", Fixture.u32(1)), ("NAM1", Fixture.u8(2, 0, 0, 30))
        ]))
        #expect(newer.flags == 2)
        #expect(newer.reverbSendPercent == 30)
    }

    @Test func aShortANAMKeepsTheDefaultParts() throws {
        let model = try SoundOutputModel(record: Fixture.record("SOPM", fields: [
            ("ANAM", Fixture.u32(0) + Fixture.f32(300))
        ]))
        let attenuation = try #require(model.attenuation)
        #expect(attenuation.minimumDistance == 300)
        #expect(attenuation.maximumDistance == 4000)
        #expect(attenuation.curve == [100, 50, 20, 5, 0])
    }

    @Test func aSpeakerModelWithNoMatrixIsSilent() throws {
        let model = try Self.outputModel(type: 1, flags: 0)
        #expect(OutputModelProfile(model: model).speakers == .silent)
    }
}
