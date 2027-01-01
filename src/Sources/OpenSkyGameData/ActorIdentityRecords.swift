// The race, sex, voice type, and name of an actor base after template inheritance, as the
// Papyrus identity natives answer them. Pure: built over the record indexes.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public struct ActorIdentityRecords: Sendable {
    public private(set) var templates: ActorTemplateResolver
    public let races: [UInt32: Race]

    public init(templates: ActorTemplateResolver, races: [UInt32: Race]) {
        self.templates = templates
        self.races = races
    }

    public init(resolver: ActorValueResolver) {
        self.init(templates: resolver.templates, races: resolver.races)
    }

    /// `useTraits` decides which record of the template chain gives the race. A
    /// placed actor passes its `roll`, which picks its leveled template.
    public func race(ofBase base: FormID, roll: LeveledRoll? = nil) -> FormID? {
        attempt { try templates.rolling(roll).resolve(base: base) }?.race.value
    }

    public func isFemale(ofBase base: FormID, roll: LeveledRoll? = nil) -> Bool? {
        attempt { try templates.rolling(roll).resolve(base: base) }?.isFemale.value
    }

    /// `VTCK` after `useTraits` inheritance. Without one, the race's `VTCK` for the sex; a
    /// missing or zero entry there is `MaleEvenToned` or `FemaleEvenToned`
    /// (docs/skyrim/formats/actors.md#other-race-fields-in-the-game).
    public func voiceType(ofBase base: FormID, roll: LeveledRoll? = nil) -> FormID? {
        guard let resolved = attempt({ try templates.rolling(roll).resolve(base: base) })
        else { return nil }
        if let own = resolved.voiceType.value {
            return own
        }
        guard let race = resolved.race.value else { return nil }
        return voiceType(ofRace: race, isFemale: resolved.isFemale.value)
    }

    /// The voice of a race for the sex; nil for an unknown race.
    public func voiceType(ofRace id: FormID, isFemale: Bool) -> FormID? {
        guard let race = races[id.rawValue] else { return nil }
        let voices = race.details.voices
        return (isFemale ? voices?.female : voices?.male) ?? Self.defaultVoice(female: isFemale)
    }

    /// `MaleEvenToned` (`0x2D`) and `FemaleEvenToned` (`0x2E`) in `Skyrim.esm`.
    static func defaultVoice(female: Bool) -> FormID {
        FormID(female ? 0x2E : 0x2D)
    }

    /// The `FULL` of an actor base, after `useBaseData`, or of a race.
    public func name(of form: FormID, roll: LeveledRoll? = nil) -> LString? {
        if templates.actors[form.rawValue] != nil {
            return attempt { try templates.rolling(roll).resolveName(base: form) }?.value
        }
        return races[form.rawValue]?.name
    }
}
