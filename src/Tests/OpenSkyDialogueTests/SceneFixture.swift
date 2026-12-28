// A three-phase scene over the dialogue fixture world: a line, a timer, and a
// phase only a global value lets start. A variant ends the timer phase on a global.

import Foundation
@testable import OpenSkyConditions
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
@testable import OpenSkyDialogueInterface
import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

enum SceneFixture {
    static let sceneID: UInt32 = 0x4000
    static let gate: UInt32 = 0x0900
    static let timerSeconds: Float = 5

    static func condition(gateEquals value: Float) -> Data {
        DialogueFixture.condition(functionIndex: 74, comparisonValue: value, parameter1: gate)
            .dropFirst(6)
    }

    /// `waitEndsOnGate` gives the timer phase the completion condition "gate is 1".
    static func scene(
        flags: UInt32 = 0,
        quest: UInt32 = DialogueRuntimeFixture.runningQuest,
        waitEndsOnGate: Bool = false
    ) throws -> CatalogScene {
        let waitConditions: [(String, Data)] = waitEndsOnGate
            ? [("CTDA", condition(gateEquals: 1))] : []
        let fields: [(String, Data)] = [
            ("EDID", ESMFixture.zstring("TestScene")), ("FNAM", ESMFixture.u32(flags)),
            ("HNAM", Data()), ("NAM0", ESMFixture.zstring("Greet")), ("NEXT", Data()),
            ("NEXT", Data()), ("HNAM", Data()),
            ("HNAM", Data()), ("NAM0", ESMFixture.zstring("Wait")), ("NEXT", Data())
        ] + waitConditions + [
            ("NEXT", Data()), ("HNAM", Data()),
            ("HNAM", Data()), ("NAM0", ESMFixture.zstring("Gated")),
            ("CTDA", condition(gateEquals: 2)), ("NEXT", Data()), ("NEXT", Data()), (
                "HNAM",
                Data()
            ),
            ("ALID", ESMFixture.i32(0)), ("DNAM", ESMFixture.u32(0)),
            ("ANAM", ESMFixture.u16(0)), ("ALID", ESMFixture.i32(0)), ("INAM", ESMFixture.u32(1)),
            ("SNAM", ESMFixture.u32(0)), ("ENAM", ESMFixture.u32(0)),
            ("DATA", ESMFixture.u32(DialogueRuntimeFixture.ordinaryTopic)), ("ANAM", Data()),
            ("ANAM", ESMFixture.u16(2)), ("INAM", ESMFixture.u32(2)), ("SNAM", ESMFixture.u32(1)),
            ("ENAM", ESMFixture.u32(1)), ("SNAM", ESMFixture.f32(timerSeconds)), ("ANAM", Data()),
            ("PNAM", ESMFixture.u32(quest))
        ]
        let record = try Scene(record: ESMFixture.record("SCEN", formID: sceneID, fields: fields))
        return CatalogScene(
            formID: FormID(sceneID),
            key: .plugin(name: DialogueFixture.pluginName, objectID: sceneID),
            scene: record
        )
    }

    /// A runtime whose quest fills alias 0 with the speaker, unless `filled` is false.
    @MainActor
    static func runtime(
        store: WorldStateStore,
        scene: CatalogScene,
        gate value: Float = 0,
        now: Double = 0,
        filled: Bool = true,
        partner: ReferenceKey? = nil,
        questStopped: Bool = false,
        host: FakeSceneHost? = nil,
        pendingLines: ScenePendingLines = ScenePendingLines(),
        others: [CatalogScene] = [],
        fragments: (any SceneFragmentDispatching)? = nil
    ) throws -> SceneRuntime {
        let quests = try DialogueRuntimeFixture.questStore()
        let questKey = try #require(quests.key(for: FormID(DialogueRuntimeFixture.runningQuest)))
        var context = try DialogueRuntimeFixture.context()
        let fills = filled
            ? [QuestAliasFill(aliasID: 0, reference: DialogueRuntimeFixture.speakerKey)]
            + (partner.map { [QuestAliasFill(aliasID: 1, reference: $0)] } ?? []) : []
        context.aliases = QuestAliasResolution(
            defaults: quests, tables: [questKey: QuestAliasState(fills: fills)]
        )
        context.globals = try GlobalResolution(defaults: GlobalFixture.store(GlobalFixture.record(
            formID: gate, editorID: "SceneGate", type: .float, value: value
        )))
        var overrides: [ReferenceKey: QuestRuntimeState] = [:]
        if questStopped, let quest = quests.quest(FormID(DialogueRuntimeFixture.runningQuest)) {
            overrides[questKey] = QuestRuntimeState.baseline(for: quest).stopping()
        }
        let dialogue = try DialogueRuntime(
            store: store,
            dialogue: DialogueRuntimeFixture.dialogueStore(),
            questStates: QuestResolution(defaults: quests, overrides: overrides),
            context: context.using(.dialogueTests)
        )
        return SceneRuntime(
            catalog: SceneCatalog(scenes: [scene] + others), dialogue: dialogue,
            fragments: fragments, host: host, pendingLines: pendingLines, now: now
        )
    }
}

/// A scene actor of `SceneFixture.timerScene`: its alias, `LNAM` flags, and behaviour `DNAM`.
struct TimerSceneActor {
    var alias: Int32
    var flags: UInt32 = 0
    var behavior: UInt32 = 0
}

extension SceneFixture {
    /// One phase with a 4 second timer on alias 0. Each actor is an alias with its
    /// `LNAM` flags and its behaviour `DNAM`.
    static func timerScene(
        _ id: UInt32, sceneFlags: UInt32 = 0,
        actors: [TimerSceneActor],
        isConversation: Bool = false
    ) throws -> CatalogScene {
        var fields: [(String, Data)] = [
            ("EDID", ESMFixture.zstring("Timer\(id)")), ("FNAM", ESMFixture.u32(sceneFlags)),
            ("HNAM", Data()), ("NEXT", Data()), ("NEXT", Data()), ("HNAM", Data())
        ]
        for actor in actors {
            fields += [
                ("ALID", ESMFixture.i32(actor.alias)), ("LNAM", ESMFixture.u32(actor.flags)),
                ("DNAM", ESMFixture.u32(actor.behavior))
            ]
        }
        fields += [
            ("ANAM", ESMFixture.u16(2)), ("ALID", ESMFixture.i32(0)), ("INAM", ESMFixture.u32(1)),
            ("SNAM", ESMFixture.u32(0)), ("ENAM", ESMFixture.u32(0)),
            ("SNAM", ESMFixture.f32(4)), ("ANAM", Data()),
            ("PNAM", ESMFixture.u32(DialogueRuntimeFixture.runningQuest))
        ]
        let record = try Scene(record: ESMFixture.record("SCEN", formID: id, fields: fields))
        return CatalogScene(
            formID: FormID(id), key: .plugin(name: DialogueFixture.pluginName, objectID: id),
            scene: record, quest: record.quest, isConversation: isConversation
        )
    }
}

extension SceneFixture {
    static let waitSceneID: UInt32 = 0x4002

    /// One phase with no actions that ends when the gate global is 1.
    static func waitScene() throws -> CatalogScene {
        let fields: [(String, Data)] = [
            ("EDID", ESMFixture.zstring("WaitScene")),
            ("HNAM", Data()), ("NAM0", ESMFixture.zstring("Wait for cell")), ("NEXT", Data()),
            ("CTDA", condition(gateEquals: 1)), ("NEXT", Data()), ("HNAM", Data()),
            ("PNAM", ESMFixture.u32(DialogueRuntimeFixture.runningQuest))
        ]
        let record = try Scene(record: ESMFixture.record(
            "SCEN",
            formID: waitSceneID,
            fields: fields
        ))
        return CatalogScene(
            formID: FormID(waitSceneID),
            key: .plugin(name: DialogueFixture.pluginName, objectID: waitSceneID),
            scene: record
        )
    }
}

extension SceneFixture {
    static let packageSceneID: UInt32 = 0x4001
    static let walkPackage: UInt32 = 0x5000

    /// Three phases. A package action holds phase 1. Phase 2 says the ordinary
    /// line, and phase 3 the scene line.
    /// The walk package runs from phase 0 to `walkEndPhase`.
    static func packageScene(walkEndPhase: UInt32 = 0) throws -> CatalogScene {
        func action(
            type: UInt16, index: UInt32, phase: UInt32, end: UInt32? = nil,
            payload: [(String, Data)]
        ) -> [(String, Data)] {
            [
                ("ANAM", ESMFixture.u16(type)),
                ("ALID", ESMFixture.i32(0)),
                ("INAM", ESMFixture.u32(index)),
                ("SNAM", ESMFixture.u32(phase)),
                ("ENAM", ESMFixture.u32(end ?? phase))
            ] + payload + [("ANAM", Data())]
        }
        func phase(_ name: String) -> [(String, Data)] {
            [
                ("HNAM", Data()),
                ("NAM0", ESMFixture.zstring(name)),
                ("NEXT", Data()),
                ("NEXT", Data()),
                ("HNAM", Data())
            ]
        }
        let fields: [(String, Data)] = [("EDID", ESMFixture.zstring("WalkScene"))]
            + phase("Walk") + phase("Ask") + phase("Answer") + [("ALID", ESMFixture.i32(0))]
            + action(
                type: 1, index: 1, phase: 0, end: walkEndPhase,
                payload: [("PNAM", ESMFixture.u32(walkPackage))]
            )
            + action(type: 0, index: 2, phase: 1, payload: [
                ("DATA", ESMFixture.u32(DialogueRuntimeFixture.ordinaryTopic))
            ])
            + action(type: 0, index: 3, phase: 2, payload: [
                ("DATA", ESMFixture.u32(DialogueRuntimeFixture.sceneTopic))
            ])
            + [("PNAM", ESMFixture.u32(DialogueRuntimeFixture.runningQuest))]
        let record = try Scene(
            record: ESMFixture.record("SCEN", formID: packageSceneID, fields: fields)
        )
        return CatalogScene(
            formID: FormID(packageSceneID),
            key: .plugin(name: DialogueFixture.pluginName, objectID: packageSceneID),
            scene: record
        )
    }
}

/// Answers the scene host from fixed values: line lengths, and a package that is
/// done once `packageDone` is set.
@MainActor
final class FakeSceneHost: SceneWorld, SceneConversationPairs {
    /// Nil while the voice file "loads".
    var lineSeconds: Float? = 2
    var sceneSeconds: Double = 0
    var sceneFragments: (any SceneFragmentDispatching)? {
        nil
    }

    var packageDone = false

    /// A load drops every package.
    func dropPackages() {
        running = [:]
    }

    private(set) var running: [ReferenceKey: [FormID]] = [:]
    var wasReplaced = false
    var isSimulated = true
    private(set) var released: [ReferenceKey] = []
    var statuses: [ReferenceKey: SceneActorStatus] = [:]
    var partnersMet = true
    var faces = true
    var packages: [ReferenceKey: FormID] = [:]

    var conversationPairs: any SceneConversationPairs {
        self
    }

    func meet(_: ReferenceKey, _: ReferenceKey) -> Bool {
        partnersMet
    }

    var isLevel = true
    var walkRefused = false
    private(set) var endedPairs: [[ReferenceKey]] = []

    func areLevel(_: ReferenceKey, _: ReferenceKey) -> Bool {
        isLevel
    }

    func isWalkRefused(_: ReferenceKey) -> Bool {
        walkRefused
    }

    func ended(_ first: ReferenceKey, _ second: ReferenceKey) {
        endedPairs.append([first, second])
    }

    func sceneSpeakerFacesPlayer(_: ReferenceKey) -> Bool {
        faces
    }

    func currentPackage(of actor: ReferenceKey) -> FormID? {
        packages[actor]
    }

    func lineDuration(of info: TopicInfo, speaker: ReferenceKey) -> Float? {
        lineSeconds
    }

    var inVoiceRange = true

    func isInVoiceRange(of _: TopicInfo, speaker _: ReferenceKey) -> Bool {
        inVoiceRange
    }

    private(set) var stoppedQuests: [FormID] = []

    func stopQuest(_ quest: FormID) {
        stoppedQuests.append(quest)
    }

    func runScenePackages(
        _ packages: [FormID], actor: ReferenceKey, owner: ScenePackageOwner
    ) -> ScenePackageState {
        guard isSimulated else { return .notSimulated }
        running[actor] = packages
        return packageDone ? .done : .running
    }

    func scenePackagesWereReplaced(actor _: ReferenceKey, owner _: ScenePackageOwner) -> Bool {
        wasReplaced
    }

    func releaseScenePackages(actor: ReferenceKey, owner: ScenePackageOwner) {
        running[actor] = nil
        released.append(actor)
    }

    func sceneActorStatus(_ actor: ReferenceKey) -> SceneActorStatus {
        statuses[actor] ?? []
    }

    var unloaded: Set<ReferenceKey> = []

    func hasLoadedBody(_ actor: ReferenceKey) -> Bool {
        !unloaded.contains(actor)
    }
}

extension SceneFixture {
    static let loopSceneID: UInt32 = 0x4003
    static let loopPause: Float = 2
    static let loopTimer: Float = 20

    /// One phase: a looping line with a fixed pause, and a timer that ends the phase.
    static func loopScene() throws -> CatalogScene {
        let fields: [(String, Data)] = [
            ("EDID", ESMFixture.zstring("LoopScene")),
            ("HNAM", Data()), ("NAM0", ESMFixture.zstring("Chatter")), ("NEXT", Data()),
            ("NEXT", Data()), ("HNAM", Data()),
            ("ALID", ESMFixture.i32(0)),
            ("ANAM", ESMFixture.u16(0)), ("ALID", ESMFixture.i32(0)), ("INAM", ESMFixture.u32(1)),
            ("FNAM", ESMFixture.u32(SceneAction.loopingFlag)),
            ("SNAM", ESMFixture.u32(0)), ("ENAM", ESMFixture.u32(0)),
            ("DATA", ESMFixture.u32(DialogueRuntimeFixture.ordinaryTopic)),
            ("DMAX", ESMFixture.f32(loopPause)), ("DMIN", ESMFixture.f32(loopPause)),
            ("ANAM", Data()),
            ("ANAM", ESMFixture.u16(2)), ("INAM", ESMFixture.u32(2)), ("SNAM", ESMFixture.u32(0)),
            ("ENAM", ESMFixture.u32(0)), ("SNAM", ESMFixture.f32(loopTimer)), ("ANAM", Data()),
            ("PNAM", ESMFixture.u32(DialogueRuntimeFixture.runningQuest))
        ]
        let record = try Scene(record: ESMFixture.record(
            "SCEN",
            formID: loopSceneID,
            fields: fields
        ))
        return CatalogScene(
            formID: FormID(loopSceneID),
            key: .plugin(name: DialogueFixture.pluginName, objectID: loopSceneID),
            scene: record
        )
    }
}

extension SceneFixture {
    static let turningSceneID: UInt32 = 0x4005

    /// A conversation of aliases 0 and 1 with one line, whose speaker faces its listener.
    static func turningScene() throws -> CatalogScene {
        let fields: [(String, Data)] = [
            ("EDID", ESMFixture.zstring("TurningScene")),
            ("HNAM", Data()), ("NEXT", Data()), ("NEXT", Data()), ("HNAM", Data()),
            ("ALID", ESMFixture.i32(0)), ("ALID", ESMFixture.i32(1)),
            ("ANAM", ESMFixture.u16(0)), ("ALID", ESMFixture.i32(0)), ("INAM", ESMFixture.u32(1)),
            ("FNAM", ESMFixture.u32(SceneAction.faceTargetFlag)),
            ("SNAM", ESMFixture.u32(0)), ("ENAM", ESMFixture.u32(0)),
            ("DATA", ESMFixture.u32(DialogueRuntimeFixture.ordinaryTopic)), ("ANAM", Data()),
            ("PNAM", ESMFixture.u32(DialogueRuntimeFixture.runningQuest))
        ]
        let record = try Scene(record: ESMFixture.record(
            "SCEN", formID: turningSceneID, fields: fields
        ))
        return CatalogScene(
            formID: FormID(turningSceneID),
            key: .plugin(name: DialogueFixture.pluginName, objectID: turningSceneID),
            scene: record, quest: record.quest, isConversation: true
        )
    }
}

extension SceneFixture {
    static let emotionSceneID: UInt32 = 0x4004

    /// One phase and two dialogue actions of alias 0: sad, then happy at 60. The second one
    /// belongs to a phase that does not exist, so it never runs.
    static func emotionScene() throws -> CatalogScene {
        func action(index: UInt32, phase: UInt32, emotion: UInt32) -> [(String, Data)] {
            [
                ("ANAM", ESMFixture.u16(0)), ("ALID", ESMFixture.i32(0)),
                ("INAM", ESMFixture.u32(index)), ("SNAM", ESMFixture.u32(phase)),
                ("ENAM", ESMFixture.u32(phase)),
                ("DATA", ESMFixture.u32(DialogueRuntimeFixture.ordinaryTopic)),
                ("DEMO", ESMFixture.u32(emotion)), ("DEVA", ESMFixture.u32(60)), ("ANAM", Data())
            ]
        }
        let fields: [(String, Data)] = [
            ("EDID", ESMFixture.zstring("EmotionScene")),
            ("HNAM", Data()), ("NEXT", Data()), ("NEXT", Data()), ("HNAM", Data()),
            ("ALID", ESMFixture.i32(0))
        ] + action(index: 1, phase: 0, emotion: 4) + action(index: 2, phase: 1, emotion: 5) + [
            ("PNAM", ESMFixture.u32(DialogueRuntimeFixture.runningQuest))
        ]
        let record = try Scene(
            record: ESMFixture.record("SCEN", formID: emotionSceneID, fields: fields)
        )
        return CatalogScene(
            formID: FormID(emotionSceneID),
            key: .plugin(name: DialogueFixture.pluginName, objectID: emotionSceneID),
            scene: record
        )
    }
}
