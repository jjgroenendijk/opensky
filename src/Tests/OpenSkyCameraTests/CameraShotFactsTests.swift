// The facts `GetVATSValue` reads: an unarmed attack is a melee action, and a cast spell is a magic
// one.

@testable import OpenSkyCamera
import OpenSkyConditions
import OpenSkyFormatsESM
import Testing

struct CameraShotFactsTests {
    @Test func anUnarmedKillIsMelee() {
        let facts = CameraShotFacts.resolution(weapon: nil, target: (FormID(0x1234), 900))
        #expect(facts.isAvailable)
        #expect(facts.targetDistance == 900)
        #expect(facts.action == CameraShotFacts.meleeAction)
        #expect(facts.weaponType == nil)
        #expect(facts.targetBase == FormID(0x1234))
    }

    @Test func theProjectileTypeIsTheBitNumberOfThePROJType() {
        let types = Projectile.Kind.allCases.map(CameraShotFacts.vatsProjectileType)
        #expect(types == Projectile.Kind.allCases.map { UInt32($0.rawValue.trailingZeroBitCount) })
    }

    @Test func aSpellShotIsAMagicActionWithItsProjectileType() {
        var facts = CameraShotFacts.resolution(weapon: nil, target: (nil, 130))
        CameraShotFacts.noteSpell(
            &facts, projectile: .beam, delivery: .aimed, castingType: .concentration
        )
        #expect(facts.action == CameraShotFacts.magicAction)
        #expect(facts.projectileType == 2)
        #expect(facts.delivery == 2)
        #expect(facts.castingType == 2)
        CameraShotFacts.noteSpell(
            &facts, projectile: nil, delivery: .selfTarget, castingType: .fireAndForget
        )
        #expect(facts.projectileType == nil)
        #expect(facts.delivery == 0)
        #expect(facts.castingType == 1)
    }
}
