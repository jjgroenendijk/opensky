// The favour test: a unique witness who likes the player lets a small crime pass.

@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
import OpenSkyEngineTesting
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

@MainActor
struct CrimeFavourTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let shop = CellSceneLocation.interior(FormID(0x900))
    private static let friend = CrimeFixture.key(CrimeFixture.Actors.resident)

    private static func terms(rank: Int8, unique: Bool = true, speech: Float = 100)
        -> CrimeFavourTerms
    {
        CrimeFavourTerms(witnessIsUnique: unique, rank: rank, speech: speech, targetFavourCost: 0)
    }

    private static func trespassGold(witnessTerms: CrimeFavourTerms) throws -> Int32 {
        let world = FakeCrimeSessionWorld()
        world.cellOwners[shop] = RecordOwnership(owner: FormID(CrimeFixture.Factions.hold))
        world.favourTerms[friend] = witnessTerms
        let coordinator = try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeFixture.runtime(),
                locations: CrimeFixture.locationStore(),
                pluginName: CrimeFixture.pluginName
            ),
            witnesses: FixedCrimeWitnesses(watching: .player, by: [friend]),
            storyEvents: nil
        )
        world.currentCellLocation = shop
        world.references = FakeCrimeReferences(cell: shop)
        world.cellLinks[shop] = FormID(CrimeFixture.Locations.shop)
        coordinator.advanceTrespass(by: 0)
        coordinator.advanceTrespass(by: 60)
        return coordinator.crimeGold(of: hold)
    }

    @Test func aCheapCrimeCostsOnePointAtFullSpeech() {
        let settings = CrimeSettings.vanilla
        #expect(CrimeFavourTest.points(
            crimeValue: 1,
            terms: Self.terms(rank: 0),
            settings: settings
        ) == 1)
        #expect(CrimeFavourTest.ignores(
            crimeValue: 1,
            terms: Self.terms(rank: 1),
            settings: settings
        ))
        #expect(!CrimeFavourTest.ignores(
            crimeValue: 1,
            terms: Self.terms(rank: 0),
            settings: settings
        ))
        #expect(!CrimeFavourTest.ignores(
            crimeValue: 1, terms: Self.terms(rank: 4, unique: false), settings: settings
        ))
    }

    @Test func theTargetFavourCostAndSpeechScaleThePoints() {
        var terms = Self.terms(rank: 0, speech: 0)
        terms.targetFavourCost = 2.9
        #expect(CrimeFavourTest.points(crimeValue: 3, terms: terms, settings: .vanilla) == 5)
        terms.speech = 50
        #expect(CrimeFavourTest.points(crimeValue: 3, terms: terms, settings: .vanilla) == 3)
    }

    @Test func pickpocketAndAnAssaultOnTheWitnessSkipTheTest() {
        let assault = CrimeEvent(kind: .assault, perpetrator: .player, victim: Self.friend)
        let pickpocket = CrimeEvent(kind: .pickpocket, perpetrator: .player, victim: Self.friend)
        let other = CrimeKey.npc
        #expect(!CrimeFavourTest.applies(to: assault, witness: Self.friend))
        #expect(CrimeFavourTest.applies(to: assault, witness: other))
        #expect(!CrimeFavourTest.applies(to: pickpocket, witness: other))
        #expect(!CrimeFavourTest.applies(
            to: CrimeEvent(kind: .theft, perpetrator: other), witness: Self.friend
        ))
    }

    @Test func theCrimeValueIsTheStolenValueOrTheWerewolfPrice() {
        let theft = CrimeEvent(kind: .theft, perpetrator: .player, stolenValue: 70)
        let werewolf = CrimeEvent(kind: .werewolf, perpetrator: .player)
        let trespass = CrimeEvent(kind: .trespass, perpetrator: .player)
        #expect(CrimeFavourTest.crimeValue(of: theft, quoted: 35) == 70)
        #expect(CrimeFavourTest.crimeValue(of: werewolf, quoted: 0) == 1000)
        #expect(CrimeFavourTest.crimeValue(of: trespass, quoted: 5) == 5)
    }

    @Test func theSettingsSetTheFavourNumbers() throws {
        let store = try GameSettingFixture.store([
            "fSpeechcraftFavorMax": .float(2), "fSpeechcraftFavorMin": .float(1),
            "fCrimeFavorMult": .float(3), "iCrimeFavorBaseValue": .integer(4)
        ])
        let favour = CrimeSettings.resolve(store: store).favour
        #expect(favour.speechMaximum == 2)
        #expect(favour.speechMinimum == 1)
        #expect(favour.multiplier == 3)
        #expect(favour.baseValue == 4)
    }

    @Test func aGoodFriendLetsATrespassPass() throws {
        #expect(try Self.trespassGold(witnessTerms: Self.terms(rank: 2)) == 0)
        #expect(try Self.trespassGold(witnessTerms: Self.terms(rank: 1)) > 0)
    }
}

private enum CrimeKey {
    static let npc = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)
}
