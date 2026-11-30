import OpenSkyCombat
import OpenSkyFormatsESM
import Testing

struct MeleeImpactChoiceTests {
    private let sword = (id: FormID?.some(FormID(0x10)), impactSet: FormID?.some(FormID(0x20)))
    private let fists = (
        id: FormID?.some(MeleeImpactChoice.defaultUnarmedWeapon),
        impactSet: FormID?.some(FormID(0x21))
    )
    private let raceSet = FormID(0x30)

    @Test func aWeaponHitPlaysTheWeaponsSet() {
        #expect(MeleeImpactChoice.dataSet(weapon: sword, raceSet: raceSet, blocked: false)
            == FormID(0x20))
    }

    @Test func bareHandsPlayTheRacesSetUnlessBlocked() {
        #expect(MeleeImpactChoice.dataSet(weapon: fists, raceSet: raceSet, blocked: false)
            == raceSet)
        #expect(MeleeImpactChoice.dataSet(weapon: fists, raceSet: raceSet, blocked: true)
            == FormID(0x21))
        #expect(MeleeImpactChoice.dataSet(weapon: (nil, nil), raceSet: raceSet, blocked: true)
            == raceSet)
    }

    @Test func aRaceWithoutNAM5KeepsTheWeaponsSet() {
        #expect(MeleeImpactChoice.dataSet(weapon: fists, raceSet: nil, blocked: false)
            == FormID(0x21))
    }
}
