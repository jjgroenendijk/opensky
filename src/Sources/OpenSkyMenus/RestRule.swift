// When the game refuses to let the player wait or sleep. The reasons and their
// texts are the `sNoWait*` and `sNoSleep*` game settings listed on the CK wiki
// "Category:Settings" page. See docs/skyrim/world/sleep-wait.md.

import Foundation
public import OpenSkyGameData

nonisolated public enum RestRefusal: String, Equatable, Sendable, CaseIterable {
    case hostileActorsNear = "HostileActorsNear"
    case alarm = "WhileAlarm"
    /// A trespass warning was given and the player has not left yet.
    case warnedToLeave = "WarnToLeave"
    case trespass = "Trespass"
    case inAir = "InAir"
    case takingHealthDamage = "TakingHealthDamage"
    /// Sleep only: other actors hold every place of the bed.
    case bedInUse = "BedInUse"
    /// Sleep only: the bed belongs to someone else.
    case ownedBed = "InOwnedBed"
    /// `SetInChargen` turned waiting off.
    case disabled = "Default"
    /// The cell or its worldspace has the Can't Wait flag.
    case cell = "InCell"

    /// The game setting that holds the text, such as `sNoWaitInAir`.
    func settingEditorID(sleeping: Bool) -> String {
        text(sleeping: sleeping).rawValue
    }

    public func text(sleeping: Bool) -> RestText {
        switch self {
        case .hostileActorsNear: sleeping ? .sleepHostileActorsNear : .waitHostileActorsNear
        case .alarm: sleeping ? .sleepWhileAlarm : .waitWhileAlarm
        case .warnedToLeave: sleeping ? .sleepWarnToLeave : .waitWarnToLeave
        case .trespass: sleeping ? .sleepTrespass : .waitTrespass
        case .bedInUse: .bedInUse
        case .ownedBed: .sleepInOwnedBed
        case .inAir: sleeping ? .sleepInAir : .waitInAir
        case .takingHealthDamage: sleeping ? .sleepTakingHealthDamage : .waitTakingHealthDamage
        case .disabled: sleeping ? .sleepDefault : .waitDefault
        case .cell: sleeping ? .sleepInCell : .waitInCell
        }
    }
}

/// The refusal texts of the rest and wait menus.
nonisolated public enum RestText: String, GameSettingTextKey {
    case sleepHostileActorsNear = "sNoSleepHostileActorsNear"
    case sleepWhileAlarm = "sNoSleepWhileAlarm"
    case sleepWarnToLeave = "sNoSleepWarnToLeave"
    case sleepTrespass = "sNoSleepTrespass"
    case sleepInOwnedBed = "sNoSleepInOwnedBed"
    case bedInUse = "sObjectInUse"
    case sleepInAir = "sNoSleepInAir"
    case sleepTakingHealthDamage = "sNoSleepTakingHealthDamage"
    case waitHostileActorsNear = "sNoWaitHostileActorsNear"
    case waitWhileAlarm = "sNoWaitWhileAlarm"
    case waitWarnToLeave = "sNoWaitWarnToLeave"
    case waitTrespass = "sNoWaitTrespass"
    case waitInAir = "sNoWaitInAir"
    case waitTakingHealthDamage = "sNoWaitTakingHealthDamage"
    case sleepDefault = "sNoSleepDefault"
    case waitDefault = "sNoWaitDefault"
    case sleepInCell = "sNoSleepInCell"
    case waitInCell = "sNoWaitInCell"

    public var fallback: String {
        let verb = rawValue.hasPrefix("sNoSleep") ? "rest" : "wait"
        return switch self {
        case .sleepHostileActorsNear, .waitHostileActorsNear:
            "Enemies are near; you cannot \(verb)."
        case .sleepWhileAlarm, .waitWhileAlarm: "Guards are after you; you cannot \(verb)."
        case .sleepWarnToLeave, .waitWarnToLeave: "You were told to leave; you cannot \(verb)."
        case .sleepTrespass, .waitTrespass: "You are trespassing; you cannot \(verb)."
        case .sleepInOwnedBed: "This bed is not yours."
        case .bedInUse: "This object is already in use by someone else."
        case .sleepInAir, .waitInAir: "You cannot \(verb) in the air."
        case .sleepTakingHealthDamage, .waitTakingHealthDamage:
            "You are losing health; you cannot \(verb)."
        case .sleepDefault, .waitDefault: "You cannot \(verb) at this time."
        case .sleepInCell, .waitInCell: "You cannot \(verb) in this location."
        }
    }
}

nonisolated public struct RestContext: Equatable, Sendable {
    public var inCombat = false
    public var hostilesNear = false
    public var alarmed = false
    public var trespassing = false
    /// A trespass warning is running and the grace period has not ended.
    public var warnedToLeave = false
    /// Other actors hold every place of the bed the player chose.
    public var bedInUse = false
    /// The bed the player chose belongs to someone else. False for the wait key.
    public var bedOwnedByOther = false
    public var inAir = false
    public var takingHealthDamage = false
    /// `SetInChargen` turned waiting off.
    public var waitingDisabled = false
    /// The cell or its worldspace has the Can't Wait flag.
    public var cellForbidsWaiting = false

    public init() {}
}

/// The game time one step of a rest passes.
nonisolated public enum RestTimeSteps {
    public static let stepSeconds = 900.0
    public static let perHour = 4
}

/// The hours a rest still has to pass. Each waits 1 s of frame time, then takes its steps
/// one a frame (docs/skyrim/world/sleep-wait.md#passing-time).
nonisolated struct RestCountdown: Equatable, Sendable {
    enum Tick: Equatable, Sendable {
        case waiting
        /// One step of game time is due; `endsHour` on the last one of an hour.
        case step(endsHour: Bool)
    }

    static let secondsPerHour = 1.0

    private(set) var hoursLeft: Int
    private(set) var hoursPassed = 0
    private(set) var isStopped = false
    private var counter = 0.0
    private var stepsDone = 0

    init(hours: Int) {
        hoursLeft = hours
    }

    /// Something in the game ended the rest. The next step that is due is the last one, and
    /// its hour counts in full (docs/skyrim/world/sleep-wait.md#what-stops-it-early).
    mutating func stop() {
        isStopped = true
    }

    mutating func advance(_ seconds: Double) -> Tick {
        counter += seconds
        guard hoursLeft > 0, counter >= Self.secondsPerHour else { return .waiting }
        stepsDone += 1
        guard isStopped || stepsDone == RestTimeSteps.perHour else {
            return .step(endsHour: false)
        }
        stepsDone = 0
        counter = 0
        hoursPassed += 1
        hoursLeft = isStopped ? 0 : hoursLeft - 1
        return .step(endsHour: true)
    }
}

nonisolated public enum RestRule {
    /// The first reason the player may not rest, or nil when resting is allowed.
    public static func refusal(_ context: RestContext) -> RestRefusal? {
        if context.waitingDisabled {
            return .disabled
        }
        if context.cellForbidsWaiting {
            return .cell
        }
        if context.inCombat || context.hostilesNear {
            return .hostileActorsNear
        }
        if context.alarmed {
            return .alarm
        }
        if context.warnedToLeave {
            return .warnedToLeave
        }
        if context.trespassing {
            return .trespass
        }
        if context.inAir {
            return .inAir
        }
        if context.takingHealthDamage {
            return .takingHealthDamage
        }
        if context.bedInUse {
            return .bedInUse
        }
        if context.bedOwnedByOther {
            return .ownedBed
        }
        return nil
    }
}
