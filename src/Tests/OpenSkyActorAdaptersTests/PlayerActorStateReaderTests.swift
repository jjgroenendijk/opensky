// The player's actor-state graph inputs come from combat, magic, keywords, and settings.

@testable import OpenSkyActorAdapters
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkySessionTesting
import Testing

@MainActor
struct PlayerActorStateReaderTests {
    private let host = ActorHost()

    @Test func aDrawnWeaponFillsTheCombatInputs() {
        let melee = FakeMeleeCombatRuntimePort()
        melee.state.drawStateValue = .drawn
        melee.weaponValue = MeleeWeaponProfile(damage: 8, reach: 1, handType: .sword)
        melee.offHandValue = .dagger
        melee.heldRightHandValue = .axe
        melee.heldLeftHandValue = .shield
        host.fakeCombat.melee = melee
        let inputs = PlayerActorStateReader(game: host).inputs(from: ActorStateGraphInputs())
        #expect(inputs.weaponDrawn)
        #expect(inputs.rightHandType == CombatHandType.sword.rawValue)
        #expect(inputs.leftHandType == CombatHandType.dagger.rawValue)
        #expect(inputs.heldRightHandType == CombatHandType.axe.rawValue)
        #expect(inputs.heldLeftHandType == CombatHandType.shield.rawValue)
    }

    @Test func aBeastRaceCastingVoicePlayerFillsTheOtherInputs() {
        host.fakeActorWorld.actorValueHolderResult = .player
        host.fakeMagicWorld.actorHasKeywordResult = true
        host.fakeMagic.wantsCastResult = true
        host.fakeMagic.shoutMachine.wantsVoice = true
        host.fakeHeadTracking.isEnabled = false
        let inputs = PlayerActorStateReader(game: host).inputs(from: ActorStateGraphInputs())
        #expect(inputs.isBeastRace)
        #expect(!inputs.weaponDrawn)
        #expect(inputs.castingLeft)
        #expect(inputs.castingRight)
        #expect(inputs.wantsVoice)
        #expect(!inputs.headTracking)
        #expect(inputs.weight == 50)
    }
}
