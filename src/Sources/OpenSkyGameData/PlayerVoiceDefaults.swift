// The player's voice type: the "Player Voice (Male)" and "Player Voice (Female)" Default
// Objects, `PVMA` and `PVFA`. See docs/skyrim/formats/actors.md#other-race-fields-in-the-game.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The voice types the game gives the player, by sex. The race `VTCK` never applies.
nonisolated public struct PlayerVoiceDefaults: Equatable, Sendable {
    public var male: FormID?
    public var female: FormID?

    public init(male: FormID? = nil, female: FormID? = nil) {
        self.male = male
        self.female = female
    }

    init(loadOrder: LoadOrderPlugins) {
        var skipped = SkippedRecords()
        let records = loadOrder.indexRecords(of: "DOBJ", skipped: &skipped) { record, _ in
            try DefaultObjects(record: record)
        }
        for objects in records.values {
            male = objects.entry(tag: "PVMA")?.object ?? male
            female = objects.entry(tag: "PVFA")?.object ?? female
        }
    }

    public func voiceType(isFemale: Bool) -> FormID? {
        isFemale ? female : male
    }
}
