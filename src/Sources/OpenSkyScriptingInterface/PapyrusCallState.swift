// The script calls that are running or waiting at a save, in a form with no runtime
// handle in it. The save writes them as `PCAL`.
// docs/opensky/scripting/papyrus-world.md#script-state-in-a-save.

public import OpenSkyFormatsESM
public import OpenSkyFormatsPEX

/// A value of a saved call. An object is named by what it stands for in the world.
nonisolated public enum PapyrusSavedValue: Equatable, Sendable {
    case none
    case boolean(Bool)
    case integer(Int32)
    case float(Float)
    case string(String)
    /// A script instance.
    case instance(PapyrusInstanceKey)
    /// A reference or a form with no script of its own type on it.
    case reference(ReferenceKey)
    /// One alias of a quest.
    case alias(quest: ReferenceKey, id: UInt32)
    /// An index into `PapyrusCallSnapshot.arrays`. Two values with one index share
    /// the array, as they did before the save.
    case array(Int)
}

nonisolated public struct PapyrusSavedArray: Equatable, Sendable {
    public var elementType: String
    public var elements: [PapyrusSavedValue]

    public init(elementType: String, elements: [PapyrusSavedValue]) {
        self.elementType = elementType
        self.elements = elements
    }
}

/// Where a returned value goes.
nonisolated public enum PapyrusSavedReturn: Equatable, Sendable {
    /// The call that started the stack: the value is the result of the whole call.
    case root
    case discard
    /// A variable of the frame below, or nil for a value nobody reads.
    case assign(String?)
}

/// The function of a saved frame. The save keeps the code, because the installed script can
/// be another one at the load.
nonisolated public struct PapyrusSavedFunction: Equatable, Sendable {
    public var place: PexFunctionPlace
    public var code: PexFunction

    public init(place: PexFunctionPlace, code: PexFunction) {
        self.place = place
        self.code = code
    }
}

/// One function of the call stack.
nonisolated public struct PapyrusFrameState: Equatable, Sendable {
    /// The script that declares the function, and the function's place in it.
    public var script: String
    public var functionOrdinal: Int
    /// The function's instruction count, to tell a changed script from the saved one.
    public var instructionCount: Int
    /// `Self` in the function, or nil in a global function.
    public var instance: PapyrusInstanceKey?
    public var completion: PapyrusSavedReturn
    public var instructionIndex: Int
    public var slots: [PapyrusSavedValue]
    /// Nil in an older save, whose frames name the function by its ordinal alone.
    public var function: PapyrusSavedFunction?

    public init(
        script: String, functionOrdinal: Int, instructionCount: Int,
        instance: PapyrusInstanceKey?, completion: PapyrusSavedReturn
    ) {
        self.script = script
        self.functionOrdinal = functionOrdinal
        self.instructionCount = instructionCount
        self.instance = instance
        self.completion = completion
        instructionIndex = 0
        slots = []
    }
}

/// What a saved call waits for.
nonisolated public enum PapyrusSavedWake: Equatable, Sendable {
    /// World time in real seconds, then the answer, or the return type's default.
    case realSeconds(Double, answer: PapyrusSavedValue?)
    /// Real seconds that also pass in a menu.
    case menuSeconds(Double)
    case gameHours(Double)
    /// The fragments of the quest's stage, then this answer.
    case questFragments(quest: ReferenceKey, answer: PapyrusSavedValue)
    /// The queued start of the quest, and then its stage fragments when asked.
    case questStart(quest: ReferenceKey, thenFragments: Bool)
    /// The walk of the story event with this number.
    case storyWalk(UInt64)
    /// Something the save does not keep, such as an animation. The call goes on at the
    /// next step with the return type's default.
    case lost
}

nonisolated public struct PapyrusCallState: Equatable, Sendable {
    /// Names the chain of calls in the script log; 0 in an older save.
    public var number: UInt64 = 0
    /// The instance whose event started the call.
    public var owner: PapyrusInstanceKey?
    /// A used-up slice holds its instance; a latent call does not.
    public var holdsInstance = false
    /// The native function the call waits in, and its return type.
    public var nativeScript = ""
    public var nativeFunction = ""
    public var returnType = ""
    public var wake: PapyrusSavedWake
    /// Where the native's answer goes in the top frame.
    public var resume: PapyrusSavedReturn
    /// Bottom of the stack first.
    public var frames: [PapyrusFrameState]
    /// The quest fragment the call belongs to.
    public var fragment: PapyrusFragmentMark?
    /// The fragments a `SetStage` waits for; nil waits for all of the quest's.
    public var awaitedTickets: Range<UInt64>?

    public init(wake: PapyrusSavedWake, resume: PapyrusSavedReturn, frames: [PapyrusFrameState]) {
        self.wake = wake
        self.resume = resume
        self.frames = frames
    }
}

/// The variables of one script that `PapyrusInstanceState` cannot hold. For a script on
/// an object those are the ones with an object or an array; for a script of a running magic
/// effect, all of them. The save writes them as `PVAR`.
nonisolated public struct PapyrusSavedScript: Equatable, Sendable {
    public struct Variable: Equatable, Sendable {
        public var declaringScript: String
        public var name: String
        public var value: PapyrusSavedValue

        public init(declaringScript: String, name: String, value: PapyrusSavedValue) {
            self.declaringScript = declaringScript
            self.name = name
            self.value = value
        }
    }

    /// The object the script is on, or the actor under the effect.
    public var target: ReferenceKey
    /// The effect's number on the actor. Nil for a script on an object.
    public var effect: UInt64?
    public var script: String
    /// The state of an effect's script; empty for any other.
    public var activeState = ""
    public var variables: [Variable]

    public init(
        target: ReferenceKey, effect: UInt64? = nil, script: String, variables: [Variable]
    ) {
        self.target = target
        self.effect = effect
        self.script = script
        self.variables = variables
    }
}

/// The declared types of one script's own variables, to find the ones that changed.
nonisolated public struct PapyrusSavedScriptTypes: Equatable, Sendable {
    public var script: String
    public var variables: [PexTypedName]

    public init(script: String, variables: [PexTypedName]) {
        self.script = script
        self.variables = variables
    }
}

/// A quest fragment that was queued and had not started.
nonisolated public struct PapyrusSavedFragmentEvent: Equatable, Sendable {
    public var target: PapyrusInstanceKey
    public var function: String
    public var mark: PapyrusFragmentMark

    public init(target: PapyrusInstanceKey, function: String, mark: PapyrusFragmentMark) {
        self.target = target
        self.function = function
        self.mark = mark
    }
}

/// The quest a script instance belongs to, so the quest's next start resets it.
nonisolated public struct PapyrusSavedQuestScript: Equatable, Sendable {
    public var key: PapyrusInstanceKey
    public var quest: ReferenceKey
    /// The alias of the script; nil for a script of the quest itself.
    public var aliasID: UInt32?
    /// The quest stopped, so the alias script hears no event of its reference.
    public var isStopped: Bool

    public init(
        key: PapyrusInstanceKey, quest: ReferenceKey, aliasID: UInt32? = nil,
        isStopped: Bool = false
    ) {
        self.key = key
        self.quest = quest
        self.aliasID = aliasID
        self.isStopped = isStopped
    }
}

/// Every saved call, oldest first, with the arrays they and the script variables share.
nonisolated public struct PapyrusCallSnapshot: Equatable, Sendable {
    public var arrays: [PapyrusSavedArray] = []
    public var calls: [PapyrusCallState] = []
    public var scripts: [PapyrusSavedScript] = []
    public var fragmentEvents: [PapyrusSavedFragmentEvent] = []
    public var questScripts: [PapyrusSavedQuestScript] = []
    public var registrations: [PapyrusSavedRegistration] = []
    /// The names of the open user logs, in order.
    public var openUserLogs: [String] = []
    /// One entry per script of a live instance, in name order.
    public var scriptTypes: [PapyrusSavedScriptTypes] = []

    public static let empty = Self()

    public init() {}

    /// The types alone say nothing, because they only describe the variables.
    public var isEmpty: Bool {
        calls.isEmpty && scripts.isEmpty && fragmentEvents.isEmpty && questScripts.isEmpty
            && registrations.isEmpty && openUserLogs.isEmpty
    }
}
