// The destruction rule and natives over a synthetic lever whose base (0x100) carries
// `DEST` data: 100 health, 3 stages declared, stage 1 at 50 percent, stage 2 at 0 percent
// that destroys. The count is 3, because the game drops a stage whose index is past it.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusNativeDestructionTests {
    private typealias Fixture = PapyrusNativeReferenceFixture

    private static func stage(
        percent: UInt8, index: UInt8, modelStage: UInt8 = 0, flags: UInt8
    ) -> Data {
        var bytes = Data([percent, index, modelStage, flags])
        bytes.append(Data(count: 16))
        return ESMFixture.field("DSTD", bytes) + ESMFixture.field("DSTF", Data())
    }

    private static let destructibleFields: Data = {
        var header = Data()
        header.appendUInt32(100)
        header.append(contentsOf: [3, 0, 0, 0])
        return ESMFixture.field("DEST", header)
            + stage(percent: 50, index: 1, modelStage: 3, flags: 0)
            + stage(percent: 0, index: 2, flags: DestructionProgress.destroy)
    }()

    private static func store() throws -> KeywordStore {
        let file = try ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup(
            "ACTI", contents: ESMFixture.record("ACTI", formID: 0x100, data: destructibleFields)
        ))
        return KeywordStore(index: RecordIndex(
            plugins: [(PapyrusWorldFixture.pluginName, file)], recordTypes: ["ACTI"]
        ))
    }

    private static func data() throws -> Destructible {
        let store = try store()
        let id = try #require(store.resolvedID(
            FormID(0x100), fromPlugin: PapyrusWorldFixture.pluginName
        ))
        return try #require(store.destructible(of: id))
    }

    @Test func damagePassesTheStagesAndTheLastDestroys() throws {
        let data = try Self.data()
        var progress = DestructionProgress()
        #expect(progress.apply(damage: 40, to: data).isEmpty)
        #expect(progress.stage == 0)
        _ = progress.apply(damage: 20, to: data)
        #expect(progress.stage == 1 && !progress.isDestroyed)
        _ = progress.apply(damage: 50, to: data)
        #expect(progress.stage == 2 && progress.isDestroyed)
    }

    @Test func noStageStoresNoDamage() {
        let bare = Destructible(
            health: 100, declaredStageCount: 0, isVATSTargetable: false, unknown: 0
        )
        var progress = DestructionProgress()
        #expect(progress.apply(damage: 60, to: bare).isEmpty)
        #expect(progress == DestructionProgress())
    }

    @Test func aBaseWithoutStagesIsNotDestructible() throws {
        let fixture = try Self.fixture()
        let file = try ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup(
            "ACTI", contents: ESMFixture.record(
                "ACTI", formID: 0x100, data: ESMFixture.field("DEST", Data(count: 8))
            )
        ))
        fixture.session.bridge.stores.keywordStore = KeywordStore(index: RecordIndex(
            plugins: [(PapyrusWorldFixture.pluginName, file)], recordTypes: ["ACTI"]
        ))
        #expect(fixture.session.bridge.destructionHealthLeft(of: fixture.key) == nil)
        #expect(fixture.call("DamageObject", arguments: [.float(60)]) == .returned(.none))
        #expect(fixture.session.bridge.scriptedState(of: fixture.key).isEmpty)
    }

    @Test func aCapStageHoldsHealthAtItsPercent() throws {
        var capped = try Self.data()
        capped.stages[0].flags = DestructionProgress.capDamage
        var progress = DestructionProgress()
        _ = progress.apply(damage: 500, to: capped)
        #expect(progress.stage == 1 && progress.damage == 50 && !progress.isDestroyed)
    }

    /// The game checks the stages in record order, so a stage listed after a lower one
    /// is never reached first.
    @Test func theStagesAreCheckedInRecordOrder() throws {
        var data = try Self.data()
        data.stages.swapAt(0, 1)
        var progress = DestructionProgress()
        #expect(progress.apply(damage: 60, to: data).isEmpty)
        #expect(progress.apply(damage: 40, to: data).map(\.index) == [2, 1])
        #expect(progress.isDestroyed)
    }

    /// Damage that is not forced stops before a stage with Ignore External Damage, and
    /// does nothing once such a stage holds.
    @Test func ignoreExternalDamageHoldsAgainstAHit() throws {
        var data = try Self.data()
        data.stages[0].flags = DestructionProgress.ignoreExternalDamage
        var progress = DestructionProgress()
        #expect(progress.apply(damage: 80, to: data, forced: false).isEmpty)
        #expect(progress.damage < 50)
        #expect(progress.apply(damage: 80, to: data).map(\.index) == [1, 2])
        var held = DestructionProgress(damage: 50, stage: 1)
        #expect(held.apply(damage: 80, to: data, forced: false).isEmpty)
        #expect(held.damage == 50)
    }

    /// An actor's percent is rounded up: 51 of 100 reaches no 50 percent stage, 50 does.
    @Test func anActorReachesAStageFromItsHealth() throws {
        let data = try Self.data()
        var progress = DestructionProgress()
        #expect(progress.reach(health: 50.5, baseHealth: 100, data: data).isEmpty)
        #expect(progress.reach(health: 50, baseHealth: 100, data: data).map(\.index) == [1])
        #expect(!progress.isDestroyed)
        #expect(progress.reach(health: 0, baseHealth: 100, data: data).map(\.index) == [2])
        #expect(progress.isDestroyed)
        #expect(progress.reach(health: 0, baseHealth: 100, data: data).isEmpty)
    }

    /// Stage indices start at 0, so an actor that reached stage 0 does not pass it again.
    @Test func anActorPassesStageZeroOnce() throws {
        var data = try Self.data()
        data.stages[0].index = 0
        data.stages[1].index = 1
        var progress = DestructionProgress()
        #expect(progress.reach(health: 40, baseHealth: 100, data: data).map(\.index) == [0])
        #expect(progress.reach(health: 30, baseHealth: 100, data: data).isEmpty)
        #expect(progress.reach(health: 0, baseHealth: 100, data: data).map(\.index) == [1])
    }

    /// The worked example: two hits of 30 on base Health 100, with a 50 percent cap stage.
    /// The cap stores 50 for the next check and leaves Health at 40.
    @Test func aCapStageStoresItsPercentAndNotHealth() throws {
        var capped = try Self.data()
        capped.stages[0].flags = DestructionProgress.capDamage
        var progress = DestructionProgress()
        #expect(progress.reach(health: 70, baseHealth: 100, data: capped).isEmpty)
        #expect(progress.damage == 30)
        #expect(progress.reach(health: 40, baseHealth: 100, data: capped).map(\.index) == [1])
        #expect(progress.damage == 50 && !progress.isDestroyed)
        #expect(progress.reach(health: 10, baseHealth: 100, data: capped).isEmpty)
        #expect(progress.reach(health: 0, baseHealth: 100, data: capped).map(\.index) == [2])
        #expect(progress.isDestroyed)
    }

    /// Base Health is cut to a whole number, and any Health above 0 counts as 1 percent.
    @Test func aSliverOfHealthKeepsTheLastStageAway() throws {
        let data = try Self.data()
        var progress = DestructionProgress()
        #expect(progress.reach(health: 0.2, baseHealth: 100.9, data: data).map(\.index) == [1])
        #expect(!progress.isDestroyed)
    }

    /// A hit stops before a stage that ignores external damage and stores its percent.
    @Test func anActorHitStopsBeforeAStageThatIgnoresExternalDamage() throws {
        var data = try Self.data()
        data.stages[1].flags |= DestructionProgress.ignoreExternalDamage
        var progress = DestructionProgress()
        #expect(progress.reach(health: 0, baseHealth: 100, data: data).map(\.index) == [1])
        #expect(!progress.isDestroyed && progress.damage == 100)
    }

    @Test func theBridgeMovesAnActorsStagesAndQueuesTheChange() throws {
        let fixture = try Self.fixture()
        let bridge = fixture.session.bridge
        #expect(bridge.reachActorDestructionStages(fixture.key, health: 40, baseHealth: 100))
        #expect(bridge.scriptedState(of: fixture.key)
            .value(ScriptedStateName.destructionStage) == 1)
        #expect(bridge.takeDestructionChanges().map(\.modelDamageStage) == [3])
        #expect(bridge.reachActorDestructionStages(fixture.key, health: 0, baseHealth: 100))
        #expect(
            bridge.takeDestructionChanges().map(\.modelDamageStage) == [3],
            "a stage without a model damage stage keeps the last one"
        )
        #expect(bridge
            .reachActorDestructionStages(.generated(99), health: 1, baseHealth: 100) == false)
    }

    /// 100 health with stages at 50 and 0 percent: after 60 damage, 40 is left to the last.
    @Test func theStagesAheadCarryTheDamageLeftToThem() throws {
        var data = try Self.data()
        data.stages[0].selfDamagePerSecond = 4
        var progress = DestructionProgress()
        #expect(progress.stagesAhead(in: data).map(\.damage) == [50, 100])
        #expect(progress.selfDamagePerSecond(in: data) == 0)
        _ = progress.apply(damage: 60, to: data)
        #expect(progress.stagesAhead(in: data).map(\.damage) == [40])
        #expect(progress.selfDamagePerSecond(in: data) == 4)
        _ = progress.apply(damage: 60, to: data)
        #expect(progress.stagesAhead(in: data).isEmpty)
    }

    /// The fixture's stages have no explosion, so nothing lies ahead of the damaged lever.
    @Test func theBridgeHandsOutADamagedObjectOnce() throws {
        let fixture = try Self.fixture()
        let bridge = fixture.session.bridge
        #expect(bridge.takeDestructionOutlooks().isEmpty)
        #expect(bridge.damageDestructible(fixture.key, amount: 10, forced: true))
        #expect(bridge.takeDestructionOutlooks() == [DestructionOutlook(
            reference: fixture.key, selfDamagePerSecond: 0, blasts: []
        )])
        #expect(bridge.takeDestructionOutlooks().isEmpty)
    }

    private static func fixture() throws -> Fixture {
        let fixture = try Fixture.make(events: [
            ("OnDestructionStageChanged", PapyrusWorldFixture.probeBody(note: "stage"))
        ])
        fixture.session.bridge.stores.keywordStore = try store()
        return fixture
    }

    @Test func theNativesStoreTheStageAndSendTheEvent() throws {
        let fixture = try Self.fixture()
        #expect(fixture.call("DamageObject", arguments: [.float(60)]) == .returned(.none))
        #expect(fixture.call("GetCurrentDestructionStage", returnType: .integer)
            == .returned(.integer(1)))
        PapyrusWorldFixture.drain(fixture.session.world)
        #expect(fixture.session.dispatch.notes == ["stage"])
        #expect(fixture.call("SetDestroyed") == .returned(.none))
        let state = fixture.session.bridge.scriptedState(of: fixture.key)
        #expect(state.flag(ScriptedStateName.destroyed) == true)
        #expect(fixture.call("ClearDestruction") == .returned(.none))
        #expect(fixture.session.bridge.scriptedState(of: fixture.key).isEmpty)
    }

    @Test func hitsAndKillsAreRecordedForTheConditions() throws {
        let fixture = try Fixture.make()
        let bridge = fixture.session.bridge
        bridge.recordHit(ScriptHitEvent(target: fixture.key, aggressor: .player))
        #expect(bridge.scriptedState(of: fixture.key).isEmpty)
        bridge.recordHit(ScriptHitEvent(target: .player, aggressor: fixture.key))
        #expect(bridge.scriptedState(of: .player)
            .form(ScriptedStateName.lastHostileActor)
            == fixture.key)
        bridge.recordKill(victim: fixture.key, killer: .player)
        #expect(bridge.scriptedState(of: fixture.key)
            .form(ScriptedStateName.killer) == .player)
    }
}
