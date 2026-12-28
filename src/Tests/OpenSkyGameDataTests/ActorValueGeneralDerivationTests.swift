// Record-derived baselines for the non-primary actor values: RACE and CLAS
// fields, the skill spread, and their decode. Expected numbers are quoted or
// hand-computed from the sources in `ActorValueDerivationGeneral.swift`.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct ActorValueGeneralDerivationTests {
    private static let oneHanded: Int32 = 6
    private static let twoHanded: Int32 = 7
    private static let block: Int32 = 9
    private static let smithing: Int32 = 10

    /// A Nord-shaped race: +10 Two-Handed and +5 Block, 300 carry weight,
    /// mass 1, unarmed damage 4.
    private static let race = Race.Stats(
        startingHealth: 50,
        startingMagicka: 50,
        startingStamina: 50,
        skillBonuses: [
            Race.SkillBonus(actorValue: twoHanded, bonus: 10),
            Race.SkillBonus(actorValue: block, bonus: 5)
        ],
        baseCarryWeight: 300,
        baseMass: 1,
        unarmedDamage: 4
    )

    // MARK: - Baselines

    /// "Skill = 15 + [Racial bonus] + ..." (UESP CLAS). Without auto-calc there
    /// is no class term, so a race's skills are the floor plus its bonuses.
    @Test func skillsAreTheFloorPlusTheRacialBonus() {
        let values = ActorValueDerivation.generalBaseValues(
            inputs: ActorValueInputs(race: Self.race)
        )
        #expect(values[Self.twoHanded] == 25)
        #expect(values[Self.block] == 20)
        #expect(values[Self.oneHanded] == 15)
        // All eighteen skills are present, because the floor applies to each.
        let skills = (ActorValueIdentity.firstSkillIndex ... ActorValueIdentity.lastSkillIndex)
        #expect(skills.allSatisfy { values[$0] != nil })
    }

    /// The race chosen in the race menu gives the player its skill bonuses.
    @Test func thePlayerStartsWithTheChosenRacesSkillBonuses() throws {
        let race = try Self.raceRecord()
        let baselines = ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(actors: [:], leveledActors: [:]),
            races: [race.formID.rawValue: race]
        ))
        let general = baselines.playerBaseline(race: race.formID).general
        #expect(general[Self.twoHanded] == 25)
        #expect(general[Self.block] == 20)
        #expect(general[Self.oneHanded] == 15)
        #expect(baselines.playerRace(chosen: nil) == nil)
    }
}

extension ActorValueGeneralDerivationTests {
    /// A playable race's NPC regains no health unless it is essential (0x2) or protected
    /// (0x800); a creature follows its race.
    @Test(arguments: [
        (UInt32(1), UInt32(0), Float(0)), (1, 0x2, 0.7), (1, 0x800, 0.7), (0, 0, 0.7)
    ])
    func anNPCsHealRateDependsOnItsRaceAndFlags(
        raceFlags: UInt32, actorFlags: UInt32, expected: Float
    ) throws {
        let race = try Self.raceRecord(flags: raceFlags)
        var raceLink = Data()
        raceLink.appendUInt32(race.formID.rawValue)
        let actor = try ActorBase(
            record: FactionFixture.decode(FactionFixture.actor(
                formID: 0x600, editorID: "Actor", flags: actorFlags,
                aiData: ESMFixture.field("RNAM", raceLink)
            )),
            localized: false
        )
        let baselines = ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(
                actors: [actor.formID.rawValue: actor], leveledActors: [:]
            ),
            races: [race.formID.rawValue: race]
        ))
        let baseline = baselines.baseline(for: .actor(base: actor.formID))
        #expect(baseline.base(at: ActorValueIdentity.rateIndex(of: .health)) == expected)
        #expect(baseline.base(at: ActorValueIdentity.rateIndex(of: .magicka)) == 3)
        #expect(baseline.base(at: ActorValueIdentity.rateMultIndex(of: .health)) == 100)
        let player = baselines.playerBaseline(race: race.formID)
        #expect(player.regenPercentPerSecond.health == 0.7)
    }

    /// Only a race with `0x40` and without `0x800` draws in the water
    /// (docs/skyrim/formats/race-data.md).
    @Test func theRaceFlagsSayWhetherItDrawsInWater() throws {
        for (flags, draws) in [(UInt32(0x40), true), (0x840, false), (0x800, false), (0, false)] {
            let race = try Self.raceRecord(flags: flags)
            let baselines = ActorValueBaselineResolver(resolver: ActorValueResolver(
                templates: ActorTemplateResolver(actors: [:], leveledActors: [:]),
                races: [race.formID.rawValue: race]
            ))
            #expect(baselines.playerBaseline(race: race.formID).drawsInWater == draws)
        }
        #expect(ActorValueBaselineResolver().playerBaseline(race: nil).drawsInWater)
    }

    /// `Bow Speed Bonus` starts at `fDefaultBowSpeedBonus`, so Steady Hand has a base to lower.
    @Test func bowSpeedBonusStartsAtTheGameSetting() {
        var settings = ActorValueLevelSettings.documentedDefaults
        #expect(ActorValueDerivation.generalBaseValues(inputs: ActorValueInputs())[78] == 1)
        settings.defaultBowSpeedBonus = 0.5
        let values = ActorValueDerivation.generalBaseValues(
            inputs: ActorValueInputs(), settings: settings
        )
        #expect(values[ActorValueIndex.bowSpeedBonus] == 0.5)
        #expect(ActorValueIdentity.name(at: ActorValueIndex.bowSpeedBonus) == "Bow Speed Bonus")
    }

    /// UESP CLAS: byte 0x04 is the trained skill "using an actor value index - 6",
    /// byte 0x05 the level; a level of 0 trains nothing.
    @Test func aTrainerClassNamesItsSkillAndLevel() throws {
        let trainer = try Self.classRecord(weights: [:], training: (skill: 3, level: 75))
        #expect(trainer.training == CharacterClass.Training(skill: Self.block, maximumLevel: 75))
        let plain = try Self.classRecord(weights: [:], training: (skill: 3, level: 0))
        #expect(plain.training == nil)
        #expect(try Self.classRecord(weights: [:], dataLength: 4).training == nil)
    }

    /// The four record fields that are actor values by name: RACE DATA's carry
    /// weight, mass and unarmed damage, and ACBS's speed multiplier.
    @Test func theRecordAuthoredValuesComeFromTheirOwnFields() {
        let values = ActorValueDerivation.generalBaseValues(
            inputs: ActorValueInputs(
                race: Self.race,
                stats: ActorBase.Stats(speedMultiplier: 135)
            )
        )
        #expect(values[ActorValueIndex.carryWeight] == 300)
        #expect(values[ActorValueIndex.mass] == 1)
        #expect(values[ActorValueIndex.unarmedDamage] == 4)
        #expect(values[ActorValueIndex.speedMult] == 135)
    }

    /// Nothing invents a resistance: an actor's records author none, so every
    /// resistance is absent from the derived table and reads the documented
    /// zero default.
    @Test func noResistanceIsDerivedFromRecords() {
        let values = ActorValueDerivation.generalBaseValues(
            inputs: ActorValueInputs(race: Self.race)
        )
        #expect(values[ActorValueIndex.resistFire] == nil)
        #expect(ActorValueIdentity.defaultValue(at: ActorValueIndex.resistFire) == 0)
    }

    // MARK: - The skill spread

    /// "Skill = 15 + [Racial bonus] + 8*(Level-1)/(Sum of class' skill
    /// weights)*[Skill weight]" (UESP CLAS). With weights summing to 8 and a
    /// level-2 actor there are exactly 8 points, so each skill gains its own
    /// weight and no leftover pass runs.
    @Test func autoCalcAddsTheClassSpreadOnTopOfTheFloor() {
        let weights = Self.skillWeights([Self.oneHanded: 5, Self.block: 3])
        let values = ActorValueDerivation.generalBaseValues(
            inputs: ActorValueInputs(
                race: Self.race,
                stats: ActorBase.Stats(levelWord: 2),
                autoCalculatesStats: true,
                skillWeights: weights
            )
        )
        #expect(values[Self.oneHanded] == 20) // 15 + 5
        #expect(values[Self.block] == 23) // 15 + 5 racial + 3
        #expect(values[Self.twoHanded] == 25) // floor + racial, no weight
    }

    /// The leftover pass: 8 points over weights summing to 3 gives two whole
    /// sets (6 points) plus 2 leftover, handed out in decreasing weight order
    /// with ties broken by descending actor-value index, and never past a
    /// skill's own weight.
    @Test func leftoverPointsFollowTheDocumentedOrder() {
        let weights = Self.skillWeights([
            Self.oneHanded: 1, Self.block: 1, Self.smithing: 1
        ])
        let spread = ActorValueDerivation.distributeSkillPoints(
            points: 8, weights: weights, room: Self.room(85)
        )
        #expect(spread[Self.smithing] == 3) // 2 sets + 1 leftover
        #expect(spread[Self.block] == 3) // 2 sets + 1 leftover
        #expect(spread[Self.oneHanded] == 2) // 2 sets, leftover ran out
        #expect(spread.values.reduce(0, +) == 8)
    }

    /// A class with no weights spreads nothing rather than dividing by zero,
    /// which would put a NaN into a skill.
    @Test func aClasslessActorSpreadsNothing() {
        #expect(ActorValueDerivation.distributeSkillPoints(
            points: 80, weights: CharacterClass.SkillWeights(), room: Self.room(85)
        ).isEmpty)
        #expect(ActorValueDerivation.distributeSkillPoints(
            points: 0, weights: Self.skillWeights([Self.block: 4]), room: Self.room(85)
        ).isEmpty)
    }

    // MARK: - Record decode

    /// RACE DATA 0x00: seven `(actor value, bonus)` byte pairs, then the fields
    /// at 0x30, 0x34 and 0x60 (UESP RACE DATA).
    @Test func decodesTheRaceFieldsThatAuthorAnActorValue() throws {
        let decoded = try Self.raceRecord()
        #expect(decoded.stats.skillBonuses == [
            Race.SkillBonus(actorValue: Self.twoHanded, bonus: 10),
            Race.SkillBonus(actorValue: Self.block, bonus: 5)
        ])
        #expect(decoded.stats.baseCarryWeight == 300)
        #expect(decoded.stats.baseMass == 1)
        #expect(decoded.stats.unarmedDamage == 4)
    }

    /// A pair whose bonus byte is zero is dropped: a race that fills fewer than
    /// seven slots leaves the rest zeroed, and a stored 0/0 pair would read as
    /// "+0 to Aggression".
    @Test func aZeroBonusPairIsNotAnActorValue() throws {
        let decoded = try Self.raceRecord(bonuses: [(actorValue: 0, bonus: 0)])
        #expect(decoded.stats.skillBonuses.isEmpty)
    }

    /// CLAS DATA 0x06: eighteen weight bytes in actor-value index order, "skill
    /// at byte 06 is One-handed; at byte 17, Enchanting" (UESP CLAS).
    @Test func decodesTheClassSkillWeights() throws {
        let decoded = try Self.classRecord(weights: [0: 5, 3: 2, 17: 9])
        #expect(decoded.skillWeights.weights.count == 18)
        #expect(decoded.skillWeights.weight(at: Self.oneHanded) == 5)
        #expect(decoded.skillWeights.weight(at: 9) == 2)
        #expect(decoded.skillWeights.weight(at: 23) == 9)
        #expect(decoded.skillWeights.weight(at: 24) == nil) // Health is no skill
        #expect(decoded.skillWeights.sum == 16)
    }

    /// A DATA too short to hold all eighteen weights yields none rather than a
    /// truncated list, because the position-to-actor-value mapping only holds
    /// for a complete block.
    @Test func aShortClassDATAYieldsNoWeights() throws {
        let decoded = try Self.classRecord(weights: [0: 5], dataLength: 0x10)
        #expect(decoded.skillWeights.weights.isEmpty)
        #expect(decoded.skillWeights.sum == 0)
    }

    /// ACBS 0x0E, which vanilla leaves at 100 for an actor nobody sped up.
    @Test func decodesTheSpeedMultiplier() throws {
        #expect(try Self.actorRecord(speedMultiplier: 100).stats.speedMultiplier == 100)
        #expect(try Self.actorRecord(speedMultiplier: 65).stats.speedMultiplier == 65)
    }

    // MARK: - Fixtures

    private static func room(_ points: Int) -> [Int32: Int] {
        Dictionary(uniqueKeysWithValues: ActorValueIdentity.skillIndices.map { ($0, points) })
    }

    private static func skillWeights(
        _ byActorValue: [Int32: UInt8]
    ) -> CharacterClass.SkillWeights {
        var weights = [UInt8](repeating: 0, count: CharacterClass.SkillWeights.count)
        for (index, weight) in byActorValue {
            let offset = Int(index - CharacterClass.SkillWeights.firstActorValue)
            guard weights.indices.contains(offset) else { continue }
            weights[offset] = weight
        }
        return CharacterClass.SkillWeights(weights: weights)
    }

    /// RACE DATA, 128 bytes (UESP RACE): seven skill pairs + 2 pad, four
    /// height/weight floats, flags at 0x20, starting attributes at 0x24, carry
    /// weight at 0x30, mass at 0x34, regen at 0x54, unarmed damage at 0x60.
    private static func raceRecord(
        bonuses: [(actorValue: UInt8, bonus: UInt8)] = [
            (actorValue: 7, bonus: 10), (actorValue: 9, bonus: 5)
        ],
        flags: UInt32 = 0
    ) throws -> Race {
        var data = Data()
        for pair in bonuses.prefix(7) {
            data.append(pair.actorValue)
            data.append(pair.bonus)
        }
        data.append(Data(count: 0x20 - data.count))
        data.appendUInt32(flags)
        for value in [Float(50), 50, 50, 300, 1] { // attributes, carry weight, mass
            data.appendUInt32(value.bitPattern)
        }
        data.append(Data(count: 0x54 - data.count))
        for percent in [Float(0.7), 3, 5] { // health, magicka, stamina regeneration
            data.appendUInt32(percent.bitPattern)
        }
        data.appendUInt32(Float(4).bitPattern) // unarmed damage
        data.append(Data(count: 128 - data.count))
        return try Race(
            record: Self.record(ESMFixture.record(
                "RACE", formID: 0x200, data: ESMFixture.field("DATA", data)
            )),
            localized: false
        )
    }

    /// CLAS DATA, 36 bytes (UESP CLAS), with the eighteen weight bytes at 0x06.
    private static func classRecord(
        weights: [Int: UInt8],
        dataLength: Int = 36,
        training: (skill: UInt8, level: UInt8) = (0, 0)
    ) throws -> CharacterClass {
        var data = Data(count: 0x04)
        data.append(training.skill)
        data.append(training.level)
        for offset in 0 ..< CharacterClass.SkillWeights.count {
            data.append(weights[offset] ?? 0)
        }
        data.append(Data(count: max(0, 36 - data.count)))
        return try CharacterClass(
            record: Self.record(ESMFixture.record(
                "CLAS", formID: 0x300, data: ESMFixture.field("DATA", data.prefix(dataLength))
            )),
            localized: false
        )
    }

    /// ACBS, 24 bytes (UESP NPC_), with the speed multiplier at 0x0E.
    private static func actorRecord(speedMultiplier: UInt16) throws -> ActorBase {
        var data = Data()
        data.appendUInt32(0) // flags
        data.appendUInt16(0) // magicka offset
        data.appendUInt16(0) // stamina offset
        data.appendUInt16(1) // level
        data.appendUInt16(0) // calc min
        data.appendUInt16(0) // calc max
        data.appendUInt16(speedMultiplier)
        data.appendUInt16(0) // disposition base
        data.appendUInt16(0) // template flags
        data.appendUInt16(0) // health offset
        data.appendUInt16(0) // bleedout override
        return try ActorBase(
            record: Self.record(ESMFixture.record(
                "NPC_", formID: 0x100, data: ESMFixture.field("ACBS", data)
            )),
            localized: false
        )
    }

    private static func record(_ bytes: Data) throws -> ESMRecord {
        let children = try ESMGroup.parseChildren(in: bytes, range: 0 ..< bytes.count)
        guard case let .record(record)? = children.first else {
            throw ESMError.malformed("fixture did not produce a record")
        }
        return record
    }
}

extension ActorValueGeneralDerivationTests {
    /// 40 points at weights 3 and 1 give 30 and 10. One-Handed has room for 12, so 18 go
    /// back to Block.
    @Test func pointsAboveTheMaximumGoToTheOtherSkills() {
        let weights = Self.skillWeights([Self.oneHanded: 3, Self.block: 1])
        var room = Self.room(85)
        room[Self.oneHanded] = 12
        let spread = ActorValueDerivation.distributeSkillPoints(
            points: 40, weights: weights, room: room
        )
        #expect(spread == [Self.oneHanded: 12, Self.block: 28])
        // With no room left the rest of the points are lost.
        room[Self.block] = 5
        #expect(ActorValueDerivation.distributeSkillPoints(
            points: 40, weights: weights, room: room
        ) == [Self.oneHanded: 12, Self.block: 5])
    }

    /// Without auto-calc a skill is DNAM's base plus its mod; race, class, and level add
    /// nothing. With auto-calc DNAM is ignored.
    @Test func authoredSkillsCountOnlyWithoutAutoCalc() {
        var stats = ActorBase.Stats(levelWord: 2)
        var base = [UInt8](repeating: 20, count: 18)
        base[1] = 60
        var mods = [UInt8](repeating: 0, count: 18)
        mods[1] = 7
        stats.skills = ActorBase.AuthoredSkills(base: base, mods: mods)
        var inputs = ActorValueInputs(
            race: Self.race, stats: stats,
            skillWeights: Self.skillWeights([Self.oneHanded: 8])
        )
        let authored = ActorValueDerivation.skillBaseValues(inputs: inputs)
        #expect(authored[Self.twoHanded] == 67)
        #expect(authored[Self.oneHanded] == 20)
        #expect(authored.count == 18)
        inputs.autoCalculatesStats = true
        let calculated = ActorValueDerivation.skillBaseValues(inputs: inputs)
        #expect(calculated[Self.twoHanded] == 25)
        #expect(calculated[Self.oneHanded] == 23)
    }
}
