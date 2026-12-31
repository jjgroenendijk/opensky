// A Shout package voice casts the highest word of its shout once the actor faces the
// target, and waits and tries again when it cannot (docs/skyrim/magic/shouts.md).

import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct AIPackageShoutTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let voice = FakeMagicShoutVoicePort()
    private let store: ShoutStore
    private static let dragon = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
    private static let shoutType = Package.Target(rawKind: 2, value: 0x1C, countOrDistance: 0)
    private static let namedShout = Package.Target(
        rawKind: 1, value: ShoutPluginFixture.Form.shout, countOrDistance: 0
    )

    /// What every wait of the procedure answers.
    private static let wait = PackageActionResult.retry(
        afterSeconds: ShoutPackageAim.checkSeconds
    )

    init() throws {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.formIDResolver = FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        host.fakeScripts.bridge = bridge
        store = try ShoutStore(plugins: [("Skyrim.esm", ShoutPluginFixture.plugin())])
        let records = FakeAIRecords()
        records.shoutStore = store
        host.aiRecords = records
        host.fakeMagic.shoutVoice = voice
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.dragon, subject: .generated
        )
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.dragon, feet: .zero, name: "dragon"
        )
        host.fakeAiWorld.bodyPointsResult = Self.points(feet: .zero)
        host.fakeAiWorld.packageActorActivityResult = .free
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    private static func points(feet: SIMD3<Float>) -> ActorBodyPoints {
        ActorBodyPoints(ActorBodyPoints.Body(feet: feet, eyeHeight: 118, fullHeight: 128))
    }

    private func shout(
        _ selector: Package.Target, options: ShoutPackageOptions = ShoutPackageOptions()
    ) -> PackageActionResult {
        adapter.worlds.packageAction(
            .shout(selector, at: Self.dragon, options: options), actor: Self.dragon
        )
    }

    /// A cast that the magic rules refuse is tried again; it does not fail its step.
    @Test(arguments: [true, false]) func aRefusedCastIsTriedAgain(casts: Bool) throws {
        let bridge = try #require(host.fakeScripts.bridge)
        bridge.castSpellResult = casts
        let result = adapter.worlds.packageAction(
            .cast(Self.namedShout, at: Self.dragon), actor: Self.dragon
        )
        #expect(result == (casts ? .done : .retry(afterSeconds: 0)))
        #expect(bridge.castSpellCalls.count == 1)
    }

    @Test func theWorldsAskTheSeatingForAnActorsKeyword() {
        #expect(!adapter.worlds.furnitureActorHasKeyword(Self.dragon, FormID(0x13794)))
    }

    /// Hold When Blocked waits while a living actor stands nearer in the line.
    @Test(arguments: [true, false]) func aBlockedShoutWaits(blocked: Bool) {
        voice.npcShoutsResult = Array(store.shouts.values)
        let marker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0xA700C)
        host.fakeActorWorld.combatActorsResult = [CombatActorObservation(
            key: .generated(7), feet: SIMD3(0, blocked ? 100 : -100, 0), name: "guard"
        )]
        let request = AIPackageShoutAdapter.Request(
            selector: Self.shoutType, target: marker,
            options: ShoutPackageOptions(holdsWhenBlocked: true)
        )
        #expect(adapter.packageActs.shout.shout(
            request, by: Self.dragon, namedSpell: { _ in nil },
            aimPoint: { _ in SIMD3(0, 1000, 0) }
        ) == Self.wait)
        #expect(voice.startPackageShoutCalls.isEmpty == blocked)
    }

    /// The procedure ends when the spell is out and the voice is free.
    @Test func theProcedureWaitsForItsShout() {
        voice.packageShoutResult = .waiting
        #expect(shout(Self.shoutType) == Self.wait)
        #expect(voice.startPackageShoutCalls.isEmpty)
        voice.packageShoutResult = .spoken
        #expect(shout(Self.shoutType) == .done)
    }

    /// Just Headtrack leaves the body, and a voice already busy ends the procedure.
    @Test func justHeadtrackCastsAndABusyVoiceEndsTheProcedure() {
        voice.npcShoutsResult = Array(store.shouts.values)
        voice.startPackageShoutResult = true
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.dragon, feet: SIMD3(0, 0, 0), name: "dragon"
        )
        #expect(shout(Self.shoutType, options: ShoutPackageOptions(justHeadtracks: true))
            == Self.wait)
        voice.npcVoiceCastResult = NPCVoiceCastReadout(
            spell: nil, words: 2, seconds: 1, recoverySeconds: 0
        )
        #expect(shout(Self.shoutType) == .done)
        #expect(voice.interruptVoiceCalls == [Self.dragon])
    }

    @Test func theShoutTypeCastsTheHighestWordOfTheFirstShout() {
        voice.npcShoutsResult = Array(store.shouts.values)
        voice.startPackageShoutResult = true
        #expect(shout(Self.shoutType) == Self.wait)
        let spell = ReferenceKey.plugin(
            name: "skyrim.esm", objectID: ShoutPluginFixture.Form.spell2
        )
        #expect(voice.startPackageShoutCalls.map(\.spell) == [spell])
        #expect(voice.startPackageShoutCalls.map(\.target) == [Self.dragon])
    }

    @Test func aNamedShoutThatCannotStartRetries() {
        #expect(shout(Self.namedShout) == Self.wait)
        #expect(voice.startPackageShoutCalls.count == 1)
    }

    /// A selector that gives no shout waits for ever; only a missing selector fails.
    @Test func noShoutWaitsAndNoSelectorFails() {
        #expect(shout(Self.shoutType) == Self.wait)
        #expect(shout(Package.Target(rawKind: 2, value: 11, countOrDistance: 0)) == Self.wait)
        #expect(adapter.worlds.packageAction(
            .shout(nil, at: Self.dragon, options: ShoutPackageOptions()), actor: Self.dragon
        ) == .failed)
    }

    /// Alduin's Helgen shout aims at a marker. Any reference is a target, at any range;
    /// one that resolves to nothing is looked for again on the next update.
    @Test func aMarkerIsATargetAndAMissingTargetWaits() {
        voice.npcShoutsResult = Array(store.shouts.values)
        voice.startPackageShoutResult = true
        let marker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0xA700C)
        let acts = adapter.packageActs
        let request = AIPackageShoutAdapter.Request(
            selector: Self.shoutType, target: marker,
            options: ShoutPackageOptions(justHeadtracks: true)
        )
        #expect(acts.shout.shout(
            request, by: Self.dragon, namedSpell: { _ in nil },
            aimPoint: { $0 == marker ? SIMD3(90000, 0, 8) : nil }
        ) == Self.wait)
        #expect(acts.shout.shout(
            request, by: Self.dragon, namedSpell: { _ in nil }, aimPoint: { _ in nil }
        ) == Self.wait)
    }

    /// Without Just Headtrack a seated shouter gets up first, and does nothing else on
    /// that update. With it, the shouter stays seated.
    @Test func aSeatedShouterStandsUnlessItOnlyTurnsItsHead() {
        voice.npcShoutsResult = Array(store.shouts.values)
        voice.startPackageShoutResult = true
        let seat = PackageSeat(
            furniture: .generated(9), index: 0,
            seat: FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
        )
        host.fakeFurniture.occupancies[Self.dragon] = FurnitureOccupancy(seat: seat, entry: 1)
        #expect(shout(Self.shoutType, options: ShoutPackageOptions(justHeadtracks: true))
            == Self.wait)
        #expect(host.fakeFurniture.standCalls.isEmpty)
        #expect(shout(Self.shoutType)
            == Self.wait)
        #expect(host.fakeFurniture.standCalls.map(\.actor) == [Self.dragon])
    }

    /// Kinds 5 and 6 name the actor that runs the package; an object or an object type
    /// names no reference, because an input never searches.
    @Test func aReferenceInputOfTheActorItselfIsTheActor() {
        let references = adapter.packageActs.references
        for kind: Int32 in [5, 6] {
            let target = Package.Target(rawKind: kind, value: 0, countOrDistance: 0)
            #expect(references.packageReference(target, actor: Self.dragon, aliasQuest: nil)
                == Self.dragon)
        }
        for kind: Int32 in [1, 2] {
            let target = Package.Target(rawKind: kind, value: 0x14, countOrDistance: 0)
            #expect(references.packageReference(target, actor: Self.dragon, aliasQuest: nil)
                == nil)
        }
    }

    /// An actor target is aimed at its upper body point, the head.
    @Test func anActorIsAimedAtItsHead() throws {
        host.fakeAiWorld.bodyPointsResult = Self.points(feet: SIMD3(10, 20, 30))
        let aim = try #require(adapter.worlds.shoutAimPoint(of: Self.dragon))
        #expect(abs(aim.z - (30 + 128 * 0.85)) < 0.001)
        #expect(aim.x == 10 && aim.y == 20)
    }
}

extension AIPackageShoutTests {
    private static let marker = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0xA700C)
    private static let bow = FormID(0x40)

    @discardableResult
    private func shoutAtMarker(
        _ aim: SIMD3<Float>, options: ShoutPackageOptions = ShoutPackageOptions()
    ) -> PackageActionResult {
        voice.npcShoutsResult = Array(store.shouts.values)
        return adapter.packageActs.shout.shout(
            AIPackageShoutAdapter.Request(
                selector: Self.shoutType, target: Self.marker, options: options
            ),
            by: Self.dragon, namedSpell: { _ in nil }, aimPoint: { _ in aim }
        )
    }

    private func holdBow(node: SIMD3<Float>) throws {
        let record = ESMFixture.record(
            "WEAP", formID: Self.bow.rawValue, data: ESMFixture.field(
                "DATA", InventoryFixture.weaponData(value: 1, weight: 1, damage: 7)
            ) + ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
                animation: 7, speed: 1, reach: 1, flags: 0
            ))
        )
        let runtime = FakeWorldItemRuntimePort()
        runtime.inventory.baselinesValue = try InventoryBaselineResolver.build(from: ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("WEAP", contents: record)
        ))
        host.fakeInventory.runtime = runtime
        let items = FakeInventoryScriptItemsPort()
        items.scriptEquippedWeaponResult = .some(Self.bow)
        host.fakeInventory.scriptItems = items
        var pose = matrix_identity_float4x4
        pose.columns.3 = SIMD4(node, 1)
        host.poses[Self.dragon] = ["Weapon": pose]
        host.fakeStreamer.referenceEntryKeyResult = try RuntimeReferenceEntry(
            key: Self.dragon, formID: FormID(0x20), isPersistent: false,
            record: .actor(placedActor(position: .zero))
        )
    }

    /// Empty hands need only the body's side; a bow needs its own line to the target.
    @Test func aBowInTheHandMustPointAtTheTarget() throws {
        shoutAtMarker(SIMD3(300, 1000, 0))
        #expect(voice.startPackageShoutCalls.count == 1)
        try holdBow(node: SIMD3(0, 0, 96))
        shoutAtMarker(SIMD3(300, 1000, 0))
        #expect(voice.startPackageShoutCalls.count == 1)
        shoutAtMarker(SIMD3(0, 1000, 96))
        #expect(voice.startPackageShoutCalls.count == 2)
    }

    /// The turn is asked for on each update, also during the shout; not with Just Headtrack.
    @Test func theTurnIsAskedForOnEachUpdate() {
        func turns() -> [Float?] {
            host.fakeStreamer.actors.faceActorCalls.map(\.toleranceDegrees)
        }
        shoutAtMarker(SIMD3(0, 1000, 0), options: ShoutPackageOptions(justHeadtracks: true))
        #expect(turns().isEmpty)
        shoutAtMarker(SIMD3(0, 1000, 0))
        #expect(turns() == [ShoutPackageAim.turnToleranceDegrees])
        voice.packageShoutResult = .waiting
        shoutAtMarker(SIMD3(0, 1000, 0))
        #expect(turns().count == 2)
    }
}
