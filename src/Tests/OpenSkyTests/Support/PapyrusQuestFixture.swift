// A synthetic QUST with VMAD scripts and a fragment tail, its store and
// runtime, and a session with quests wired. The `Quest` script has only
// `native` members, like `Quest.psc`, so `SetStage(10)` dispatches as the
// native once `PapyrusWorldRuntime.resolveScript` loads the parent chain.

public import Foundation
@testable public import OpenSkyFormatsESM
@testable public import OpenSkyFormatsPEX
public import OpenSkyFormatsTesting
@testable public import OpenSkyGameData
@testable import OpenSkyQuests
@testable public import OpenSkyQuestsInterface
@testable import OpenSkyScripting
public import OpenSkyScriptingFixtures
public import OpenSkyScriptingInterface
@testable public import OpenSkyWorldState
import Testing

public enum PapyrusQuestFixture {
    public static let questObjectID: UInt32 = 0x0000_0700
    public static let questEditorID = "OpenSkyProbeQuest"
    public static let questScript = "OpenSkyProbeQuestScript"
    public static let fragmentScript = "QF_OpenSkyProbeQuest_00000700"
    /// Stage the fragment hangs off, and the one the gate loop sets.
    public static let fragmentStage: UInt16 = 10
    /// A stage flagged `startUpStage`, so setting it starts a dormant quest.
    public static let startUpStage: UInt16 = 5
    /// A stage flagged `shutDownStage`.
    public static let shutDownStage: UInt16 = 90
    public static let objectiveIndex: UInt16 = 10
    /// The reference the quest's one alias is forced onto, and its
    /// `ReferenceAlias` script.
    public static let aliasReferenceObjectID: UInt32 = 0x0000_0701
    public static let aliasScript = "OpenSkyProbeAliasScript"
    public static let aliasID: UInt32 = 0

    public static var aliasReferenceKey: ReferenceKey {
        .plugin(name: PapyrusWorldFixture.pluginName, objectID: aliasReferenceObjectID)
    }

    public static func aliasInstanceKey(_ scriptName: String) -> PapyrusInstanceKey {
        PapyrusInstanceKey(reference: aliasReferenceKey, scriptName: scriptName)
    }

    public static var questFormID: FormID {
        FormID(questObjectID)
    }

    public static var questKey: ReferenceKey {
        .plugin(name: PapyrusWorldFixture.pluginName, objectID: questObjectID)
    }

    public static func instanceKey(_ scriptName: String) -> PapyrusInstanceKey {
        PapyrusInstanceKey(reference: questKey, scriptName: scriptName)
    }

    // MARK: - Record

    /// The QUST under test: two stages, a start-up and a shut-down stage, one
    /// objective, one quest script, and a stage-10 `Fragment_0`. `aliases` are
    /// ALST groups after ANAM; `aliasScripts` are alias sections in the VMAD tail.
    public static func quest(
        startGameEnabled: Bool = true,
        runsOnce: Bool = false,
        scripts: [VMADFixture.Script]? = nil,
        fragments: [QuestFixture.Fragment]? = nil,
        aliases: Data = Data(),
        aliasScripts: [QuestFixture.AliasScripts] = []
    ) throws -> Quest {
        let tail = QuestFixture.fragmentTail(
            fileName: fragmentScript,
            fragments: fragments ?? [
                QuestFixture.Fragment(
                    stage: fragmentStage, script: fragmentScript, function: "Fragment_0"
                )
            ],
            aliases: aliasScripts
        )
        // Assembled step by step rather than as one expression: a single
        // fifteen-term `+` chain over `Data` is what makes the type checker
        // give up (`unable to type-check this expression in reasonable time`).
        var fields = QuestFixture.editorID(questEditorID)
        fields += QuestFixture.general(
            flags: (startGameEnabled ? 1 : 0) | (runsOnce ? 0x0100 : 0)
        )
        fields += QuestFixture.vmad(
            scripts: scripts ?? [VMADFixture.Script(questScript, properties: [])],
            tail: tail
        )
        fields += QuestFixture.stage(startUpStage, flags: UInt8(1 << 1))
        fields += QuestFixture.logEntry(text: "Started.")
        fields += QuestFixture.stage(fragmentStage)
        fields += QuestFixture.logEntry(text: "Advanced.")
        // One stage item per fragment: a fragment runs only when its item applies.
        let itemCount = (fragments ?? []).filter { $0.stage == fragmentStage }
            .map { Int($0.logEntry) + 1 }.max() ?? 1
        for _ in 1 ..< max(1, itemCount) {
            fields += QuestFixture.logEntry()
        }
        fields += QuestFixture.stage(20)
        fields += QuestFixture.logEntry(text: "Later.")
        fields += QuestFixture.stage(shutDownStage, flags: UInt8(1 << 2))
        fields += QuestFixture.logEntry(text: "Done.")
        fields += QuestFixture.objective(objectiveIndex, text: "Do the thing")
        if !aliases.isEmpty {
            fields += QuestFixture.marker("ANAM")
            fields += aliases
        }
        return try QuestFixture.quest(formID: questObjectID, fields: fields)
    }

    /// A store over one quest, keyed by the same resolver every other Papyrus
    /// fixture uses so quest keys and reference keys agree.
    public static func store(_ quest: Quest) -> QuestStore {
        QuestStore(quests: [quest], resolver: PapyrusWorldFixture.resolver)
    }

    // MARK: - Scripts

    /// `Quest.psc` as far as these tests need it: every member declared
    /// `native`, so the interpreter resolves the call and names the family.
    public static func questClassObject() -> PexObject {
        let natives = [
            ("SetStage", "Bool"), ("SetCurrentStageID", "Bool"),
            ("GetStage", "Int"), ("GetCurrentStageID", "Int"),
            ("GetStageDone", "Bool"), ("IsStageDone", "Bool"),
            ("Start", "Bool"), ("Stop", "None"), ("IsRunning", "Bool"),
            ("IsCompleted", "Bool"), ("CompleteQuest", "None"),
            ("SetObjectiveDisplayed", "None"), ("SetObjectiveCompleted", "None"),
            ("SetObjectiveFailed", "None")
        ]
        let parameters = [
            "SetStage": ["Int"], "SetCurrentStageID": ["Int"],
            "GetStageDone": ["Int"], "IsStageDone": ["Int"],
            "SetObjectiveDisplayed": ["Int", "Bool", "Bool"],
            "SetObjectiveCompleted": ["Int", "Bool"], "SetObjectiveFailed": ["Int", "Bool"]
        ]
        return PexFixture.runtimeObject(
            name: "Quest",
            states: [PapyrusTestSupport.state(functions: natives.map { name, returnType in
                (name, PexFixture.runtimeFunction(
                    returnType: returnType,
                    flags: .native,
                    parameters: parameters[name, default: []].enumerated().map { index, type in
                        PexTypedName(name: "argument\(index)", typeName: type)
                    },
                    instructions: []
                ))
            })]
        )
    }

    /// The quest's own script: records its `OnInit`, and advances the quest to
    /// the fragment stage when something sends it `OnProbeAdvance`.
    public static func questScriptObject() -> PexObject {
        PexFixture.runtimeObject(
            name: questScript,
            parent: "Quest",
            states: [PapyrusTestSupport.state(functions: [
                ("OnInit", PapyrusWorldFixture.probeBody(note: "quest.oninit")),
                ("OnProbeAdvance", setStageBody(fragmentStage))
            ])]
        )
    }

    /// The generated fragment script, which records the stage it ran for.
    public static func fragmentScriptObject(
        functions: [(String, PexFunction)]? = nil
    ) -> PexObject {
        PexFixture.runtimeObject(
            name: fragmentScript,
            parent: "Quest",
            states: [PapyrusTestSupport.state(functions: functions ?? [
                ("Fragment_0", PapyrusWorldFixture.probeBody(note: "fragment.10")),
                ("OnInit", PapyrusWorldFixture.probeBody(note: "fragment.oninit"))
            ])]
        )
    }

    /// Every script object a quest session needs, plus whatever the caller adds.
    ///
    /// - Parameter fragmentFunctions: replaces the fragment script's functions,
    ///   for a test that runs a different fragment set.
    public static func objects(
        _ extra: [PexObject] = [],
        fragmentFunctions: [(String, PexFunction)]? = nil
    ) -> [PexObject] {
        [
            questClassObject(),
            questScriptObject(),
            fragmentScriptObject(functions: fragmentFunctions)
        ] + extra
    }

    /// One forced-reference alias onto `aliasReferenceObjectID`.
    public static func forcedAlias(
        id: UInt32 = aliasID,
        name: String = "ProbeTarget",
        reference: UInt32 = aliasReferenceObjectID,
        flags: UInt32 = 0
    ) -> Data {
        QuestFixture.alias(
            id: id,
            name: name,
            flags: flags,
            fill: QuestFixture.word("ALFR", reference)
        )
    }

    /// One alias-script section naming this quest's alias `id`.
    public static func aliasScriptSection(
        id: UInt32 = aliasID,
        scripts: [VMADFixture.Script]? = nil
    ) -> QuestFixture.AliasScripts {
        QuestFixture.AliasScripts(
            object: ScriptObjectReference(
                formID: questFormID, alias: Int16(id), unused: 0
            ),
            scripts: scripts ?? [VMADFixture.Script(aliasScript, properties: [])]
        )
    }

    /// The `ReferenceAlias` script the alias carries, which records its
    /// `OnInit` the way every other probe script does.
    public static func aliasScriptObject() -> PexObject {
        PexFixture.runtimeObject(
            name: aliasScript,
            states: [PapyrusTestSupport.state(functions: [
                ("OnInit", PapyrusWorldFixture.probeBody(note: "alias.oninit"))
            ])]
        )
    }

    /// `self.SetStage(stage)`, the call a quest script makes to advance itself.
    public static func setStageBody(_ stage: UInt16) -> PexFunction {
        PexFixture.runtimeFunction(instructions: [
            PapyrusTestSupport.instruction(
                .callMethod,
                .identifier("SetStage"),
                .identifier("self"),
                .identifier("::nonevar"),
                .integer(1),
                .integer(Int32(stage))
            )
        ])
    }

    // MARK: - Session

    /// A world session with the quest layer wired and, unless told otherwise,
    /// the running quests' scripts already instantiated.
    ///
    /// `OnInit` is left queued: call `PapyrusWorldFixture.drain(_:)` to run it.
    @MainActor
    public static func session(
        quest: Quest,
        objects questObjects: [PexObject]? = nil,
        entries: [RuntimeReferenceEntry] = [],
        worldState: WorldStateStore = WorldStateStore(),
        attachQuests: Bool = true
    ) -> PapyrusWorldFixture.Session {
        let session = PapyrusWorldFixture.session(
            objects: questObjects ?? objects(),
            entries: entries,
            worldState: worldState,
            attach: !entries.isEmpty
        )
        session.bridge.questRuntime = QuestRuntime(
            store: session.worldState, quests: store(quest)
        )
        if attachQuests {
            session.bridge.attachRunningQuestScripts()
        }
        return session
    }

    /// The quest's effective state in a session, or a recorded failure.
    @MainActor
    public static func state(
        _ session: PapyrusWorldFixture.Session
    ) throws -> QuestRuntimeState {
        try #require(session.bridge.questRuntime).state(of: questFormID)
    }
}
