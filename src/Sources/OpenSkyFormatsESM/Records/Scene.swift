// SCEN scene: a quest-owned script of phases, actors, and actions. Phases,
// actors, and actions are runs whose order matters, so the decoder walks the
// fields in sequence. Layout and sources: docs/skyrim/formats/scenes.md.

public import Foundation
public import OpenSkyFormatsCore

nonisolated public struct ScenePhase: Equatable, Sendable {
    public var name: String?
    public var startConditions: [Condition] = []
    public var completionConditions: [Condition] = []
    /// WNAM, the editor width.
    var editorWidth: UInt32?
}

nonisolated public struct SceneActor: Equatable, Sendable {
    /// ALID, a quest alias ID.
    public let aliasID: Int32
    /// LNAM: 0x01 no player activation, 0x02 optional.
    var flags: UInt32?
    /// DNAM: pause and end bits for death, combat, dialogue, and observed combat.
    var behaviorFlags: UInt32?
}

nonisolated public struct SceneDialogue: Equatable, Sendable {
    /// DATA, a DIAL.
    public var topic: FormID?
    /// HTID, the alias the speaker looks at.
    public var headtrackAliasID: Int32?
    public var loopingMax: Float?
    public var loopingMin: Float?
    /// DEMO and DEVA: the emotion the speaker's face shows while its line has none
    /// (docs/skyrim/dialogue/scenes.md#emotion).
    public var emotionType: UInt32?
    public var emotionValue: UInt32?
}

nonisolated public enum SceneActionPayload: Equatable, Sendable {
    case dialogue(SceneDialogue)
    /// PNAM packages in order.
    case package([FormID])
    /// SNAM duration in seconds.
    case timer(Float?)
    /// An action type xEdit does not name.
    case unknown
}

nonisolated public struct SceneAction: Equatable, Sendable {
    /// ANAM type: 0 dialogue, 1 package, 2 timer. Others are kept.
    public let type: UInt16
    var name: String?
    public var aliasID: Int32?
    /// LNAM. xEdit leaves it unnamed, so it stays raw.
    var unknownLNAM: Data?
    public var index: UInt32?
    /// FNAM: 0x8000 face target, 0x10000 looping, 0x20000 headtrack player.
    public var flags: UInt32?
    public var startPhase: UInt32?
    public var endPhase: UInt32?
    public var payload: SceneActionPayload

    /// FNAM bit of a dialogue action that repeats its line.
    public static let loopingFlag: UInt32 = 0x10000
    /// FNAM bit of a dialogue action whose speaker turns to its listener first.
    public static let faceTargetFlag: UInt32 = 0x8000
    /// FNAM bit of a dialogue action whose speaker looks at the player.
    public static let headtrackPlayerFlag: UInt32 = 0x20000
}

/// VNAM: per-event behavior for all actors. Each value is 0 normal, 1 pause, 2 end, 3 don't set.
nonisolated public struct SceneActorBehavior: Equatable, Sendable {
    let death: UInt32
    let combat: UInt32
    let dialogue: UInt32
    let observeCombat: UInt32
}

nonisolated public struct Scene: Equatable, Sendable {
    public struct Flags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let beginOnQuestStart = Flags(rawValue: 0x01)
        public static let stopQuestOnEnd = Flags(rawValue: 0x02)
        static let showAllText = Flags(rawValue: 0x04)
        public static let repeatConditionsWhileTrue = Flags(rawValue: 0x08)
        public static let interruptible = Flags(rawValue: 0x10)
    }

    public let formID: FormID
    public let editorID: String?
    public let flags: Flags
    public let phases: [ScenePhase]
    public let actors: [SceneActor]
    public let actions: [SceneAction]
    /// PNAM, the owning QUST.
    public let quest: FormID?
    /// INAM.
    public let lastActionIndex: UInt32?
    public let actorBehavior: SceneActorBehavior?
    public let conditions: [Condition]
    public let scriptData: ScriptData
    public let skipped: FieldTally

    public init(record: ESMRecord) throws {
        var walk = try SceneFieldWalk(record: record)
        walk.run()
        formID = walk.fields.formID
        editorID = walk.editorID
        flags = Flags(rawValue: walk.flags)
        phases = walk.phases
        actors = walk.actors
        actions = walk.actions
        quest = walk.quest
        lastActionIndex = walk.lastActionIndex
        actorBehavior = walk.actorBehavior
        conditions = walk.conditions.conditions
        scriptData = walk.scriptData
        skipped = walk.fields.finish()
    }
}

nonisolated extension SceneActor {
    /// DNAM bits: what the scene does when the actor dies, fights, talks to the player,
    /// or watches a fight.
    public struct Behavior: OptionSet, Equatable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let deathPause = Behavior(rawValue: 0x01)
        public static let deathEnd = Behavior(rawValue: 0x02)
        /// What an actor with no `DNAM` gets: death ends, combat ends, dialogue pauses.
        static let standard: Behavior = [.deathEnd, .combatEnd, .dialoguePause]
        public static let combatPause = Behavior(rawValue: 0x04)
        public static let combatEnd = Behavior(rawValue: 0x08)
        public static let dialoguePause = Behavior(rawValue: 0x10)
        public static let dialogueEnd = Behavior(rawValue: 0x20)
        public static let observeCombatPause = Behavior(rawValue: 0x40)
        public static let observeCombatEnd = Behavior(rawValue: 0x80)
    }

    public var behavior: Behavior {
        behaviorFlags.map(Behavior.init(rawValue:)) ?? .standard
    }

    /// LNAM 0x01: the player cannot activate this actor while the scene plays.
    public var blocksActivation: Bool {
        (flags ?? 0) & 0x01 != 0
    }

    /// LNAM 0x02: the scene does not wait for this actor to leave another scene.
    public var isOptional: Bool {
        (flags ?? 0) & 0x02 != 0
    }
}
