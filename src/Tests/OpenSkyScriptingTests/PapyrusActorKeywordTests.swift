// `HasKeyword` and `GetBaseObject` on a placed actor and on the player.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusActorKeywordTests {
    private static let own: UInt32 = 0x10
    private static let ofRace: UInt32 = 0x11
    private static let other: UInt32 = 0x12

    private let session: PapyrusWorldFixture.Session
    private let registry: PapyrusNativeRegistry
    private let actor: ReferenceKey

    init() throws {
        let entry = try PapyrusWorldFixture.actorEntry(
            objectID: 0x900, base: 0x50, scripts: [.init("Bandit", properties: [])]
        )
        session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldFixture.eventScript("Bandit", events: [])], entries: [entry]
        )
        registry = PapyrusWorldFixture.registry(for: session)
        actor = entry.key
        let file = try KeywordFixture.plugin(keywords: [Self.own, Self.ofRace, Self.other].map {
            KeywordFixture.recordBytes(formID: $0, editorID: "Keyword\($0)")
        })
        let bridge = session.bridge
        bridge.stores.keywordStore = KeywordStore(
            plugins: [(PapyrusWorldFixture.pluginName, file)]
        )
        bridge.formIDResolver = FormIDResolver(
            pluginName: PapyrusWorldFixture.pluginName, masters: []
        )
        var recorded = ActorValueBaseline(
            maximums: .zero, regenPercentPerSecond: .zero, race: FormID(0x60)
        )
        recorded.actorKeywords = [FormID(Self.own)]
        recorded.raceKeywords = [FormID(Self.ofRace)]
        var values = FixedActorValues(store: session.worldState)
        values.recorded = recorded
        bridge.natives.actor.actorValueRuntime = { [values] in values }
    }

    private func key(_ raw: UInt32) -> ReferenceKey {
        .plugin(name: PapyrusWorldFixture.pluginName, objectID: raw)
    }

    private func hasKeyword(_ form: ReferenceKey, _ keyword: PapyrusValue) -> PapyrusNativeResult {
        registry.invoke(PapyrusWorldFixture.methodCall(
            "Form", "HasKeyword", receiver: session.world.objectHandle(for: form),
            arguments: [keyword], returnType: .boolean
        ))
    }

    @Test func anActorHasTheKeywordsOfItsRecordAndItsRaceNow() {
        for form in [actor, session.bridge.playerKey] {
            for (raw, expected) in [(Self.own, true), (Self.ofRace, true), (Self.other, false)] {
                let keyword = PapyrusValue.object(session.world.objectHandle(for: key(raw)))
                #expect(hasKeyword(form, keyword) == .returned(.boolean(expected)))
            }
            #expect(hasKeyword(form, .none) == .returned(.boolean(false)))
        }
    }

    @Test func aTemporaryBaseHasNoKeywordOfTheRace() {
        let base = session.worldState.temporaryBase(of: actor, in: PapyrusWorldFixture.cell)
        for (raw, expected) in [(Self.own, true), (Self.ofRace, false)] {
            let keyword = PapyrusValue.object(session.world.objectHandle(for: key(raw)))
            #expect(hasKeyword(base, keyword) == .returned(.boolean(expected)))
        }
    }

    @Test func theBaseObjectOfThePlayerIsItsRecord() {
        let result = registry.invoke(PapyrusWorldFixture.methodCall(
            "ObjectReference", "GetBaseObject",
            receiver: session.world.objectHandle(for: session.bridge.playerKey),
            arguments: [], returnType: .object("Form")
        ))
        #expect(result == .returned(.object(session.world.objectHandle(for: key(0x7)))))
    }
}
