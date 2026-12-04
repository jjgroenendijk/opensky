// PACK decoder tests use synthetic field bytes only. No game records or
// extracted assets are fixtures (AGENTS.md legal boundary).

import Foundation
@testable import OpenSkyAIPackages
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyWorldState
import Testing

struct PackageRecordTests {
    @Test func decodesBoundedHeaderPublicDataAndProcedureNames() throws {
        let fields = Self.travelPackageFields()
        let record = try PackageFixture.record(formID: 0x100, fields: fields)
        let package = try PackageDecoder.decode(record)
        #expect(package.formID == FormID(0x100))
        #expect(package.general.flags.contains(.mustComplete))
        #expect(package.general.kind == .package)
        #expect(package.general.preferredSpeed == .run)
        #expect(package.general.interruptOverride == 4)
        #expect(package.general.interruptFlags == 0x0102)
        #expect(package.scriptData.scripts.map(\.name) == ["PackageScript"])
        #expect(package.schedule.hour == 20)
        #expect(package.schedule.minute == 10)
        #expect(package.schedule.durationMinutes == 240)
        #expect(package.conditions.conditions.map(\.functionIndex) == [35])
        #expect(package.template == FormID(0x200))
        #expect(package.dataInputs.map(\.index) == [3, 7])
        #expect(package.procedureTypes == ["Travel"])

        guard case let .location(location) = package.dataInputs[0].value else {
            Issue.record("first public input was not a location")
            return
        }
        #expect(location.kind == .nearReference)
        #expect(location.formID == FormID(0x300))
        #expect(location.radius == 512)
        guard case let .target(target) = package.dataInputs[1].value else {
            Issue.record("second public input was not a target")
            return
        }
        #expect(target.kind == .actor)
        #expect(target.value == 0)
        #expect(target.countOrDistance == 1)
        #expect(package.dataInputs.map(\.type) == ["Location", "SingleRef"])
    }

    /// The flags docs/formats/packages.md names, at their xEdit bits.
    @Test func generalFlagBitsMatchXEdit() {
        let named: [(Package.GeneralFlags, UInt32)] = [
            (.mustComplete, 0x0000_0004), (.maintainSpeedAtGoal, 0x0000_0008),
            (.oncePerDay, 0x0000_0400), (.usesPreferredSpeed, 0x0000_2000),
            (.alwaysSneak, 0x0002_0000), (.ignoreCombat, 0x0010_0000),
            (.weaponsUnequipped, 0x0020_0000), (.weaponDrawn, 0x0080_0000),
            (.wearSleepOutfit, 0x2000_0000)
        ]
        for (flag, bits) in named {
            #expect(flag.rawValue == bits)
        }
    }

    @Test func preservesUnknownGeneralAndPublicKinds() throws {
        let fields = PackageFixture.general(kind: 250, speed: 249)
            + PackageFixture.schedule()
            + PackageFixture.counter()
            + ESMFixture.field("ANAM", ESMFixture.zstring("Location"))
            + ESMFixture.field("PLDT", PackageFixture.location(kind: 99, value: 7, radius: 8))
            + ESMFixture.field("XNAM", Data())
        let package = try PackageDecoder.decode(PackageFixture.record(fields: fields))
        #expect(package.general.kind == .unknown(250))
        #expect(package.general.preferredSpeed == .walk)
        guard case let .location(location) = package.dataInputs[0].value else {
            Issue.record("unknown location did not survive as location data")
            return
        }
        #expect(location.kind == nil)
        #expect(location.rawKind == 99)
    }

    @Test func aTopicInputOfTypeOneHoldsADialogueSubtype() throws {
        var pdto = Data()
        pdto.appendUInt32(1)
        pdto.append(Data("HELO".utf8))
        let fields = PackageFixture.general() + PackageFixture.schedule()
            + PackageFixture.counter()
            + ESMFixture.field("ANAM", ESMFixture.zstring("Topic"))
            + ESMFixture.field("PDTO", pdto)
        let package = try PackageDecoder.decode(PackageFixture.record(fields: fields))
        #expect(package.dataInputs.first?.value == .topicSubtype("HELO"))
    }

    @Test func rejectsWrongRecordAndMalformedFixedWidthFields() throws {
        let wrong = ESMFixture.record("NPC_", data: Data())
        #expect(throws: ESMError.self) {
            _ = try PackageDecoder.decode(PackageFixture.parse(wrong))
        }
        for (type, bytes) in [("PKDT", 11), ("PSDT", 11), ("PKCU", 11)] {
            let fields = ESMFixture.field(type, Data(count: bytes))
            #expect(throws: ESMError.self) {
                _ = try PackageDecoder.decode(PackageFixture.record(fields: fields))
            }
        }
        for (type, bytes) in [("PLDT", 8), ("PTDA", 8)] {
            let valueType = type == "PLDT" ? "Location" : "SingleRef"
            let fields = PackageFixture.general() + PackageFixture.schedule()
                + PackageFixture.counter()
                + ESMFixture.field("ANAM", ESMFixture.zstring(valueType))
                + ESMFixture.field(type, Data(count: bytes))
            #expect(throws: ESMError.self) {
                _ = try PackageDecoder.decode(PackageFixture.record(fields: fields))
            }
        }
    }

    @Test func scheduleMatchesEdgesWrapsAndCalendarGroups() {
        let evening = PackageFixture.scheduleValue(hour: 20, minute: 10, duration: 240)
        #expect(!evening.matches(GameClock(hour: 20)))
        #expect(evening.matches(GameClock(hour: 20.1667)))
        #expect(evening.matches(GameClock(hour: 0)))
        #expect(!evening.matches(GameClock(hour: 0.1667)))
        #expect(evening.minutesUntilBoundary(after: GameClock(hour: 20)) == 10)

        let sundas = PackageFixture.scheduleValue(weekday: 0)
        let morndas = PackageFixture.scheduleValue(weekday: 1)
        #expect(sundas.matches(GameClock(hour: 12)))
        #expect(!morndas.matches(GameClock(hour: 12)))
        var nextDay = GameClock(hour: 12)
        nextDay.advance(wallDelta: 4320, timescale: 20)
        #expect(morndas.matches(nextDay))

        let sundasOvernight = PackageFixture.scheduleValue(
            weekday: 0, hour: 20, duration: 480
        )
        #expect(sundasOvernight.matches(GameClock(hour: 23)))
        var morndasMorning = GameClock(hour: 1)
        morndasMorning.advance(wallDelta: 4320, timescale: 20)
        #expect(sundasOvernight.matches(morndasMorning))
        #expect(!sundasOvernight.matches(GameClock(hour: 1)))
    }

    private static func travelPackageFields() -> Data {
        let condition = ConditionEvaluatorFixture.field(
            comparisonValue: Float(1).bitPattern,
            functionIndex: 35,
            runOn: 2,
            reference: 0x700
        ).data
        var fields = PackageFixture.general(
            flags: 0x2404, kind: 18, interruptOverride: 4, speed: 2, interruptFlags: 0x0102
        )
        fields += PackageFixture.schedule(hour: 20, minute: 10, duration: 240)
        fields += ESMFixture.field("CTDA", condition)
        fields += ESMFixture.field(
            "VMAD", VMADFixture.payload(scripts: [VMADFixture.Script(
                "PackageScript",
                properties: []
            )])
        )
        fields += PackageFixture.counter(template: 0x200)
        fields += ESMFixture.field("ANAM", ESMFixture.zstring("Location"))
        let locationBytes = PackageFixture.location(kind: 0, value: 0x300, radius: 512)
        fields += ESMFixture.field("PLDT", locationBytes)
        fields += ESMFixture.field("ANAM", ESMFixture.zstring("SingleRef"))
        fields += ESMFixture.field(
            "PTDA", PackageFixture.target(kind: 6, value: 0, tail: 1)
        )
        fields += ESMFixture.field("UNAM", Data([3])) + ESMFixture.field("UNAM", Data([7]))
        fields += ESMFixture.field("XNAM", Data())
        fields += ESMFixture.field("ANAM", ESMFixture.zstring("Procedure"))
        fields += ESMFixture.field("PNAM", ESMFixture.zstring("Travel"))
        fields += ESMFixture.field("POBA", Data())
        return fields
    }
}
