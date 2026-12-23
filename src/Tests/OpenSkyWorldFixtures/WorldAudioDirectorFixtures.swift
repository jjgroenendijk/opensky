// Shared synthetic fixtures for the WorldAudioSoundDirector test suites: an
// offline-rendering engine, a stubbed file loader, and in-code SNDR/SOUN and
// REGN plugins. No real audio device, no VFS, no extracted game file.

import AVFAudio
import Foundation
@testable public import OpenSkyAudio
@testable public import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable public import OpenSkyGameData
@testable public import OpenSkyWorld
@testable public import OpenSkyWorldInterface
import simd
import Testing

@MainActor
public enum WorldAudioDirectorFixture {
    public static let sampleRate = 44100.0

    /// Synthetic region shape for the ambience cases.
    public struct Region {
        public let id: UInt32
        public let sounds: [Sound]

        public init(
            id: UInt32,
            sounds: [Sound]
        ) {
            self.id = id
            self.sounds = sounds
        }
    }

    /// Synthetic RDSA entry.
    public struct Sound {
        public let sound: UInt32
        public let flags: UInt32
        public let chance: Float

        public init(
            sound: UInt32,
            flags: UInt32,
            chance: Float
        ) {
            self.sound = sound
            self.flags = flags
            self.chance = chance
        }
    }

    /// Engine in manual offline-rendering mode, so tests never touch an output
    /// device and never depend on decode-queue timing.
    public static func makeRunningEngine() throws -> WorldAudioEngine {
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)
        )
        let engine = WorldAudioEngine(manualRenderingFormat: format)
        engine.isEnabled = true
        try #require(engine.isRunning, "offline engine failed: \(engine.unavailableReason ?? "")")
        return engine
    }

    /// A stereo file plays without a position; `channelCount: 1` gives a placed sound.
    public static func makeDirector(
        engine: WorldAudioEngine,
        soundStore: SoundRecordStore?,
        weatherStore: WeatherStore? = nil,
        channelCount: UInt16 = 2
    ) -> WorldAudioSoundDirector {
        WorldAudioSoundDirector(
            engine: engine,
            soundStore: soundStore,
            weatherStore: weatherStore,
            aspcStore: nil,
            fileLoader: { _ in XWMFixture.file(channelCount: channelCount) }
        )
    }

    /// Director wired to one region (`0x100`) whose sound area names the looping
    /// sound `0xAAA`, the shape every ambience case needs.
    public static func makeAmbienceDirector(engine: WorldAudioEngine) -> WorldAudioSoundDirector {
        makeDirector(
            engine: engine,
            soundStore: makeSoundStore(
                soundID: 0xAAA, descriptorID: 0xBBB, tracks: ["ambient/cave.xwm"], loops: true
            ),
            weatherStore: makeWeatherStore(regions: [
                Region(id: 0x100, sounds: [Sound(sound: 0xAAA, flags: 0, chance: 1)])
            ])
        )
    }

    /// Ambience context naming region `0x100`, the one `makeAmbienceDirector`
    /// knows about.
    public static let regionContext = AmbienceContext(
        regions: [FormID(0x100)], acousticSpace: nil, isInterior: false
    )

    /// The player enters a cell with `context`, and the next check starts its loop.
    public static func enter(_ context: AmbienceContext, _ director: WorldAudioSoundDirector) {
        director.handleAmbienceContext(context)
        director.tickAmbience(deltaTime: 1)
    }

    public static func makeWeatherStore(regions: [Region]) -> WeatherStore {
        var bytes = Data()
        for region in regions {
            var soundHeader = Data()
            soundHeader.appendUInt32(7) // type: sound
            soundHeader.append(contentsOf: [0x00, 1])
            soundHeader.appendUInt16(0)
            var rdsa = Data()
            for entry in region.sounds {
                rdsa.appendUInt32(entry.sound)
                rdsa.appendUInt32(entry.flags)
                rdsa.appendUInt32(entry.chance.bitPattern)
            }
            var fields = ESMFixture.field("EDID", ESMFixture.zstring("Region\(region.id)"))
            fields += ESMFixture.field("RDAT", soundHeader)
            if !rdsa.isEmpty {
                fields += ESMFixture.field("RDSA", rdsa)
            }
            bytes += ESMFixture.record("REGN", formID: region.id, data: fields)
        }
        let plugin = ESMFixture.tes4() + ESMFixture.topGroup("REGN", contents: bytes)
        do {
            return try WeatherStore(file: ESMFile(data: plugin))
        } catch {
            preconditionFailure("synthetic fixture failed: \(error)")
        }
    }

    public static func makeSoundStore(
        soundID: UInt32,
        descriptorID: UInt32,
        tracks: [String],
        category: AudioCategory = .effects,
        loops: Bool = false,
        editorID: String? = nil,
        outputModel: UInt32? = nil
    ) -> SoundRecordStore {
        let categoryID: UInt32 = 0xCCC
        var descriptorFields = editorID.map { ESMFixture.field("EDID", ESMFixture.zstring($0)) }
            ?? Data()
        descriptorFields += ESMFixture.field("GNAM", uint32(categoryID))
        if let outputModel {
            descriptorFields += ESMFixture.field("ONAM", uint32(outputModel))
        }
        if loops {
            descriptorFields += ESMFixture.field("LNAM", Data([0, 8, 0, 0])) // selector 8: loop
        }
        for track in tracks {
            descriptorFields += ESMFixture.field("ANAM", ESMFixture.zstring(track))
        }
        let soundFields = ESMFixture.field("SDSC", uint32(descriptorID))
        let categoryFields = ESMFixture.field(
            "EDID", ESMFixture.zstring(category.soundCategoryEditorID)
        ) + ESMFixture.field("FNAM", uint32(2))
        let plugin = ESMFixture.tes4()
            + ESMFixture.topGroup("SNDR", contents: ESMFixture.record(
                "SNDR", formID: descriptorID,
                data: ESMFixture.soundDescriptorType + descriptorFields
            ))
            + ESMFixture.topGroup("SOUN", contents: ESMFixture.record(
                "SOUN", formID: soundID, data: soundFields
            ))
            + ESMFixture.topGroup("SNCT", contents: ESMFixture.record(
                "SNCT", formID: categoryID, data: categoryFields
            ))
        do {
            return try SoundRecordStore(file: ESMFile(data: plugin))
        } catch {
            preconditionFailure("synthetic fixture failed: \(error)")
        }
    }

    public static func makeInteractionEvent(
        sounds: ModelBase.Sounds?,
        action: InteractionAction = .open
    ) -> InteractionEvent {
        InteractionEvent(target: InteractionTarget(
            interaction: PlacedInteraction(
                reference: FormID(1),
                base: FormID(2),
                position: SIMD3<Float>(10, 0, 0),
                name: "Test",
                action: action,
                actionLabel: action.defaultLabel,
                sounds: sounds
            ),
            hitPosition: SIMD3<Float>(10, 0, 0),
            distance: 5
        ))
    }

    private static func uint32(_ value: UInt32) -> Data {
        var data = Data()
        data.appendUInt32(value)
        return data
    }
}
