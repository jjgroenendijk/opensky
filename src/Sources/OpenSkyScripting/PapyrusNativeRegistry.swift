// Case-insensitive native lookup and its bounded headless log.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyScriptingInterface

nonisolated public struct PapyrusNativeFunction: Sendable {
    public typealias Body = @MainActor @Sendable (
        PapyrusNativeCall,
        PapyrusNativeContext
    ) -> PapyrusNativeResult

    public let scriptName: String
    public let functionName: String
    public let body: Body

    public var key: PapyrusNativeKey {
        PapyrusNativeKey(scriptName: scriptName, functionName: functionName)
    }
}

nonisolated public final class PapyrusNativeLog {
    public let entryLimit: Int
    public let messageLimit: Int

    public private(set) var messages: [String] = []
    public private(set) var total = 0

    public init(entryLimit: Int = 256, messageLimit: Int = 1024) {
        self.entryLimit = max(1, entryLimit)
        self.messageLimit = max(1, messageLimit)
    }

    public func append(_ message: String) {
        total += 1
        messages.append(String(message.prefix(messageLimit)))
        if messages.count > entryLimit {
            messages.removeFirst(messages.count - entryLimit)
        }
    }
}

public final class PapyrusNativeContext {
    public var random: ConditionRandom
    public let log: PapyrusNativeLog
    /// The world a native may read and change, or nil in a headless runtime. A native
    /// that needs it fails rather than guessing.
    public let world: (any PapyrusWorldBridge)?
    /// The script log files, which `Debug` writes to.
    public let logBook: ScriptLogBook
    /// True while a menu-time step runs, the only time a script runs in a menu.
    public var isInMenuMode = false

    public init(
        seed: UInt64 = ConditionRandom.defaultSeed,
        log: PapyrusNativeLog = PapyrusNativeLog(),
        world: (any PapyrusWorldBridge)? = nil,
        logBook: ScriptLogBook = ScriptLogBook()
    ) {
        self.logBook = logBook
        random = ConditionRandom(seed: seed)
        self.log = log
        self.world = world
    }
}

public struct PapyrusNativeRegistry: PapyrusNativeDispatch {
    static var empty: PapyrusNativeRegistry {
        PapyrusNativeRegistry()
    }

    private static let logger = EngineLogger(
        subsystem: Bundle.main.bundleIdentifier ?? "OpenSky",
        category: "PapyrusNatives"
    )

    public let context: PapyrusNativeContext
    private var functions: [PapyrusNativeKey: PapyrusNativeFunction] = [:]

    public init(context: PapyrusNativeContext = PapyrusNativeContext()) {
        self.context = context
    }

    public mutating func register(_ function: PapyrusNativeFunction) {
        functions[function.key] = function
    }

    public func invoke(_ call: PapyrusNativeCall) -> PapyrusNativeResult {
        guard let function = functions[call.key] else {
            let message = "Unimplemented native \(call.qualifiedName)"
            context.log.append(message)
            Self.logger.info("\(message, privacy: .public)")
            return .failed(.unimplemented(call.qualifiedName))
        }
        if
            Self.needsObject(call), let receiver = call.receiver,
            (context.world as? PapyrusWorldStateBridge)?.itemScripts.hasNoObject(receiver) == true
        {
            return .failed(.noNativeObject(
                function: call.qualifiedName, detail: "an inventory item has no reference"
            ))
        }
        return function.body(call, context)
    }

    /// Every `ObjectReference` function but the registrations, which belong to the script.
    private static func needsObject(_ call: PapyrusNativeCall) -> Bool {
        let name = call.functionName.lowercased()
        return call.scriptName.lowercased() == "objectreference"
            && !name.hasPrefix("registerfor") && !name.hasPrefix("unregisterfor")
            && !name.hasSuffix("inventoryeventfilter") && !name.hasSuffix("inventoryeventfilters")
    }

    public func contains(scriptName: String, functionName: String) -> Bool {
        functions[
            PapyrusNativeKey(scriptName: scriptName, functionName: functionName)
        ] != nil
    }

    var count: Int {
        functions.count
    }

    /// Every registered native as the registration spells it, sorted by key.
    var registeredNames: [(scriptName: String, functionName: String)] {
        functions.values
            .sorted { lhs, rhs in
                (lhs.key.scriptName, lhs.key.functionName)
                    < (rhs.key.scriptName, rhs.key.functionName)
            }
            .map { ($0.scriptName, $0.functionName) }
    }
}
