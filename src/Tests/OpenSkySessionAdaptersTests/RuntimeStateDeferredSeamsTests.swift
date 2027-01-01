// The live condition context builds each view at its first read. These tests read
// every deferred view once, against a session with no game loaded.

import Foundation
import OpenSkyAudio
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct RuntimeStateDeferredSeamsTests {
    private let host = SessionHost()

    private func context(crime: CrimeConditionResolution = .empty) -> ConditionContext {
        host.fakeStreamer.residents.residentReferencePlacesResult = ReferencePlaces()
        host.fakePerception.perceptionResolutionResult = PerceptionFixture.nobodyDetects
        host.fakeCrime.conditionResolutionResult = crime
        host.fakeFactions.conditionResolutionResult = .empty
        host.fakeActorGraphWorld.graphVariableResolutionResult = .empty
        host.fakeMagic.magicConditionResolutionResult = .empty
        host.fakeScenes.conditionResolutionResult = .empty
        (host.fakeIdleWorld.idles as? FakeIdlePort)?.furnitureResolutionValue = .empty
        let world = RuntimeStateWorldAdapter(
            game: host, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        return world.conditionContext(crosshair: nil, globals: .empty, indexing: [])
    }

    @Test func theScriptSceneAndWorldViewsBuildWhenRead() {
        let context = context()
        _ = context[resolution: ScriptVariableResolution.self]
        _ = context[resolution: ScriptedStateConditionResolution.self]
        _ = context[resolution: SceneConditionResolution.self]
        _ = context[resolution: WeatherConditionResolution.self]
        _ = context[resolution: FurnitureConditionResolution.self]
        _ = context[resolution: GraphVariableResolution.self]
        #expect(context[resolution: MenuConditionResolution.self].isMenuOpen == false)
        #expect(context[resolution: DialogueResolution.self].speakerInDialogue == nil)
    }

    /// The voice says which response the actor speaks now, and the memory gives its emotion.
    @Test func anActorsSpeechComesFromItsVoiceAndItsLastLine() {
        let farmer = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
        var memory = ActorSpeechMemory()
        memory.note([], by: farmer, greetsPlayer: true)
        host.fakeDialogue.speech = memory
        host.fakeAudio.speechMomentResult = SpeechMoment(file: 0, isTalking: true)
        let speech = context()[resolution: DialogueResolution.self].speech
        #expect(speech[farmer]?.isTalking == true)
        #expect(speech[farmer]?.greetsPlayer == true)
        #expect(speech.count == 1)
        host.fakeAudio.speechMomentResult = nil
        #expect(context()[resolution: DialogueResolution.self].speech[farmer]?.isTalking == false)
    }

    @Test func theCrimeFactionAndInventoryViewsBuildWhenRead() {
        let context = context()
        #expect(context[resolution: CrimeConditionResolution.self].situation?
            .trespassWarnings.isEmpty != false)
        _ = context[resolution: FactionConditionResolution.self]
        _ = context[resolution: InventoryConditionResolution.self]
        _ = context[resolution: PackageConditionResolution.self]
    }

    /// `GetCurrentAIProcedure` names each package that the game made itself. The look at a body
    /// lies on the watch of a fight, and a guard in the arrest talk pursues no more.
    @Test func thePackagesOfTheGameAnswerTheirSteps() {
        let keys = (0 ..< 7).map { ReferenceKey.plugin(name: "base.esm", objectID: 0x20 + $0) }
        host.fakeDialogue.stays = [keys[0]]
        let loop = FakeCombatLoopRuntimePort()
        loop.aggroFleers = [keys[1]]
        host.fakeCombat.loop = loop
        var social = SocialState()
        let watch = SocialSpectator(threats: [], startedAt: 0)
        social.spectators = [keys[2]: watch, keys[3]: watch]
        social.finders = [keys[3]: SocialFinder(body: keys[4], startedAt: 0)]
        let events = FakeSocialEventPort()
        events.stateValue = social
        host.fakeStoryManager.social = events
        host.fakeVehicleWorld.playerFeed = .cannibal
        let runtime = FakeActorPackageRuntimePort()
        runtime.conditionResolutionResult = PackageConditionResolution(facts: [:])
        host.fakePackages.runtime = runtime
        let packages = context(crime: CrimeConditionResolution(
            situation: CrimeSituation(alarmed: [keys[5], keys[6]], arrestingGuard: keys[6])
        ))[resolution: PackageConditionResolution.self]
        let steps = keys.map { packages.facts(of: $0)??.step }
        #expect(steps == [.follow, .flee, .watchFight, .travel, nil, .pursue, nil])
        #expect(packages.facts(of: .player)??.step == .cannibalFeed)
    }

    @Test func theReferenceViewsBuildWhenRead() {
        let context = context()
        _ = context[resolution: MotionConditionResolution.self]
        _ = context[resolution: PlaceConditionResolution.self]
        #expect(context.data.keywords == nil)
    }

    @Test func perksVoicesAndOwnersAreReadPerActor() {
        let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
        let perk = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
        host.fakePerks.ownershipResult = [perk]
        host.fakeDialogueWorld.voiceTypeResult = FormID(0x40)
        let context = context()
        #expect(context.perks.facts.fact(of: actor) == [perk])
        #expect(context.dialogue.voiceType(of: actor) == FormID(0x40))
        #expect(context.dialogue.talking(to: actor).voiceType(of: actor) == FormID(0x40))
        #expect(context.factions.facts.fact(of: actor) == nil)
    }
}
