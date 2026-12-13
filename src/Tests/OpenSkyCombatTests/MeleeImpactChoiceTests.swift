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

    @Test func aBashPlaysTheShieldSetThenTheWeaponSetThenTheSwing() {
        let shield = FormID(0x40), weapon = FormID(0x41), swing = FormID(0x42)
        #expect(MeleeImpactChoice.bashDataSet(shield: shield, weapon: weapon, swing: swing)
            == shield)
        #expect(MeleeImpactChoice.bashDataSet(shield: nil, weapon: weapon, swing: swing)
            == weapon)
        #expect(MeleeImpactChoice.bashDataSet(shield: nil, weapon: nil, swing: swing) == swing)
    }

    @Test func aShieldBlockStrikesTheShieldsMaterialElseTheRaces() {
        let race = FormID(0x50)
        let plain = MeleeBlockGear(wearsShield: true, weaponMaterial: FormID(0x52))
        #expect(MeleeImpactChoice.blockedMaterial(plain, race: race) == race)
        let metal = MeleeBlockGear(wearsShield: true, shieldMaterial: FormID(0x51))
        #expect(MeleeImpactChoice.blockedMaterial(metal, race: race) == FormID(0x51))
    }

    @Test func aWeaponBlockStrikesTheWeaponsMaterialOrNothing() {
        let race = FormID(0x50)
        let blade = MeleeBlockGear(wearsShield: false, weaponMaterial: FormID(0x52))
        #expect(MeleeImpactChoice.blockedMaterial(blade, race: race) == FormID(0x52))
        let bare = MeleeBlockGear(wearsShield: false)
        #expect(MeleeImpactChoice.blockedMaterial(bare, race: race) == nil)
    }
}
