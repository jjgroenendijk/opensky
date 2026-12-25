// The game's sound category mix: each SNCT's static volume down its parent chain, and the
// default-object categories that fade or pause in menus, duck under dialogue, or mute under
// water. Pure; the engine applies it. See docs/skyrim/audio/sound-mix.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// The `DOBJ` tags that name a sound category with a rule.
nonisolated public enum SoundCategoryRole: String, CaseIterable, Sendable {
    case pausedDuringMenuFade = "PDMC"
    case pausedDuringMenuImmediate = "PIMC"
    case pausedDuringLoading = "PDLC"
    case fadesInDialogue = "SFDC"
    case dialogueVoice = "DDSC"
    case nonDialogueVoice = "NDSC"
    case music = "MDSC"
    case statsMute = "SMSC"
    /// Its sounds change pitch with the speed of time.
    case timeSensitive = "TSSC"

    /// Each role's category, merged by tag over every plugin's `DOBJ`; the last wins.
    public static func roles(
        in loadOrder: LoadOrderPlugins, skipped: inout SkippedRecords
    ) -> [SoundCategoryRole: FormID] {
        let versions = loadOrder.decodeEveryVersion(of: "DOBJ", skipped: &skipped) {
            try DefaultObjects(record: $0)
        }
        var result: [SoundCategoryRole: FormID] = [:]
        for key in versions.keys.sorted() {
            for version in versions[key] ?? [] {
                for role in allCases {
                    guard let entry = version.entry(tag: role.rawValue) else { continue }
                    result[role] = entry.object
                }
            }
        }
        return result
    }
}

/// The `[Audio]` INI seconds of the menu fade and the music duck.
nonisolated public struct SoundMixTimings: Equatable, Sendable {
    public var musicDuckSeconds: Float = 6
    public var musicUnduckSeconds: Float = 8
    public var menuFadeOutSeconds: Float = 3
    public var menuFadeInSeconds: Float = 1

    public init() {}

    public init(ini: INISettings) {
        func read(_ key: String, _ fallback: Float) -> Float {
            ini.float(section: "Audio", key: key)?.value ?? fallback
        }
        musicDuckSeconds = read("fMusicDuckingSeconds", musicDuckSeconds)
        musicUnduckSeconds = read("fMusicUnDuckingSeconds", musicUnduckSeconds)
        menuFadeOutSeconds = read("fMenuModeFadeOutTime", menuFadeOutSeconds)
        menuFadeInSeconds = read("fMenuModeFadeInTime", menuFadeInSeconds)
    }
}

/// What the mix follows each frame.
nonisolated public struct SoundMixInputs: Equatable, Sendable {
    public var menuMode = false
    public var loading = false
    public var dialogue = false
    public var submerged = false
    public var statsMenu = false
    /// A movie that mutes audio plays.
    public var movieMute = false
    /// The world's share of normal speed: slow time, times the kill camera's factor.
    public var timeScale: Float = 1

    public init(
        menuMode: Bool = false, loading: Bool = false, dialogue: Bool = false,
        submerged: Bool = false, statsMenu: Bool = false, movieMute: Bool = false
    ) {
        self.menuMode = menuMode
        self.loading = loading
        self.dialogue = dialogue
        self.submerged = submerged
        self.statsMenu = statsMenu
        self.movieMute = movieMute
    }
}

/// One category's share of the mix now, and whether its sounds hold still.
nonisolated public struct SoundCategoryLevel: Equatable, Sendable {
    public var gain: Float
    public var paused: Bool
    /// A movie mutes the category, so a sound that starts now pauses at once.
    public var isUnderMovie = false

    public init(gain: Float, paused: Bool, isUnderMovie: Bool = false) {
        self.gain = gain
        self.paused = paused
        self.isUnderMovie = isUnderMovie
    }
}

nonisolated public struct SoundCategoryMix: Sendable {
    /// Music's level under dialogue; OpenSky's value.
    public static let musicDuckLevel: Float = 0.4
    /// The level of the dialogue-fade sounds under dialogue; OpenSky's.
    public static let dialogueDuckLevel: Float = 0.5
    /// A movie that mutes audio fades the master category down by this in this time, and then
    /// pauses it (docs/skyrim/ui/movies.md#sound).
    public static let movieMuteDecibels: Float = -40
    public static let movieFadeSeconds: Float = 0.1
    /// The time pitch follows only a larger change of the time scale.
    static let timePitchStep: Float = 0.05

    public let categories: [UInt32: SoundCategory]
    public let roles: [SoundCategoryRole: FormID]
    public var timings: SoundMixTimings
    public private(set) var inputs = SoundMixInputs()
    /// 1 out of menus; falls to 0 over the menu fade-out time.
    public private(set) var menuLevel: Float = 1
    public private(set) var dialogueLevel: Float = 1
    public private(set) var musicLevel: Float = 1
    /// 0 with no muting movie; falls to `movieMuteDecibels` under one.
    public private(set) var movieDecibels: Float = 0
    /// The pitch multiplier of the time-sensitive category.
    public private(set) var timePitch: Float = 1
    /// The audio menu value of each category, by FormID; a category without one keeps 1.
    public private(set) var menuValues: [UInt32: Float] = [:]

    public init(
        categories: [UInt32: SoundCategory], roles: [SoundCategoryRole: FormID],
        timings: SoundMixTimings = SoundMixTimings()
    ) {
        self.categories = categories
        self.roles = roles
        self.timings = timings
    }

    public mutating func advance(_ inputs: SoundMixInputs, seconds: Float) {
        self.inputs = inputs
        let step = max(seconds.isFinite ? seconds : 0, 0)
        menuLevel = Self.ramp(
            menuLevel, to: inputs.menuMode ? 0 : 1, seconds: step,
            spans: (down: timings.menuFadeOutSeconds, up: timings.menuFadeInSeconds)
        )
        dialogueLevel = Self.ramp(
            dialogueLevel, to: inputs.dialogue ? Self.dialogueDuckLevel : 1, seconds: step,
            spans: (down: timings.musicDuckSeconds, up: timings.musicUnduckSeconds)
        )
        musicLevel = Self.ramp(
            musicLevel, to: inputs.dialogue ? Self.musicDuckLevel : 1, seconds: step,
            spans: (down: timings.musicDuckSeconds, up: timings.musicUnduckSeconds)
        )
        let movieStep = -Self.movieMuteDecibels / Self.movieFadeSeconds * step
        movieDecibels = inputs.movieMute
            ? max(movieDecibels - movieStep, Self.movieMuteDecibels)
            : min(movieDecibels + movieStep, 0)
        if abs(inputs.timeScale - timePitch) > Self.timePitchStep {
            timePitch = inputs.timeScale
        }
    }

    /// The settings key of a category: its editor ID, or its FormID in hex without one.
    public static func menuKey(of category: SoundCategory) -> String {
        category.editorID ?? {
            let hex = String(category.formID.rawValue, radix: 16, uppercase: true)
            return "0x" + String(repeating: "0", count: max(0, 8 - hex.count)) + hex
        }()
    }

    /// Takes the menu values by settings key; a key that names no category is ignored.
    public mutating func setMenuValues(_ values: [String: Float]) {
        let byKey = Dictionary(
            values.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { _, last in last }
        )
        menuValues = categories.compactMapValues { category in
            byKey[Self.menuKey(of: category).lowercased()].map { min(max($0, 0), 1) }
        }
    }

    /// The category with `editorID`, for a sound that names none.
    func category(editorID: String) -> FormID? {
        categories.values.first { $0.editorID?.caseInsensitiveCompare(editorID) == .orderedSame }?
            .formID
    }

    /// The level of a sound in `category`, walking its parents to the master category.
    public func level(of category: FormID?) -> SoundCategoryLevel {
        var gain: Float = 1
        var paused = false
        var isUnderMovie = false
        var current = category
        var visited: Set<FormID> = []
        while let id = current, visited.insert(id).inserted, let node = categories[id.rawValue] {
            gain *= (node.staticVolumeMultiplier ?? 1) * (menuValues[id.rawValue] ?? 1)
            if node.flags.contains(.muteWhenSubmerged), inputs.submerged {
                gain = 0
            }
            for role in roles.filter({ $0.value == id }).map(\.key) {
                apply(role, gain: &gain, paused: &paused)
            }
            if node.parent == nil {
                gain *= pow(10, movieDecibels / 20)
                isUnderMovie = inputs.movieMute
                paused = paused || (isUnderMovie && movieDecibels <= Self.movieMuteDecibels)
            }
            current = node.parent
        }
        return SoundCategoryLevel(
            gain: max(gain, 0), paused: paused, isUnderMovie: isUnderMovie
        )
    }

    /// The pitch multipliers of `category` and its parents. Only a sound that starts reads
    /// it: one that plays keeps its rate.
    func pitchMultiplier(of category: FormID?) -> Float {
        guard let timed = roles[.timeSensitive] else { return 1 }
        var current = category
        var visited: Set<FormID> = []
        while let id = current, visited.insert(id).inserted {
            if id == timed {
                return timePitch
            }
            current = categories[id.rawValue]?.parent
        }
        return 1
    }

    private func apply(_ role: SoundCategoryRole, gain: inout Float, paused: inout Bool) {
        switch role {
        case .pausedDuringMenuFade:
            gain *= menuLevel
            paused = paused || (inputs.menuMode && menuLevel <= 0)
        case .pausedDuringMenuImmediate:
            paused = paused || inputs.menuMode
        case .pausedDuringLoading:
            paused = paused || inputs.loading
        case .fadesInDialogue:
            gain *= dialogueLevel
        case .music:
            gain *= musicLevel
        case .statsMute:
            if inputs.statsMenu {
                gain = 0
            }
        case .dialogueVoice, .nonDialogueVoice, .timeSensitive:
            break
        }
    }

    /// Moves `value` toward `target` at a rate that crosses the full range in the
    /// `down` span's seconds when falling and the `up` span's seconds when rising.
    static func ramp(
        _ value: Float,
        to target: Float,
        seconds: Float,
        spans: (down: Float, up: Float)
    ) -> Float {
        let span = target < value ? spans.down : spans.up
        guard span > 0 else { return target }
        let step = seconds / span
        return target < value ? max(target, value - step) : min(target, value + step)
    }
}
