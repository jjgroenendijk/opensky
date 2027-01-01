// The mark of an actor the player bribed or intimidated, conditions 402 `IsBribedbyPlayer`
// and 116 `IsIntimidatedbyPlayer`. See docs/skyrim/dialogue/speech-checks.md#the-mark.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
public import OpenSkyWorldState

/// An actor holds one of the two at a time.
nonisolated public enum PlayerDeal: String, CaseIterable, Sendable {
    case bribed
    case intimidated
}

nonisolated extension ScriptedReferenceState {
    /// A clear takes the mark away, whichever kind it is.
    public mutating func setDeal(_ deal: PlayerDeal?, on clock: GameClock?) {
        for kind in PlayerDeal.allCases {
            setFlag(kind.rawValue, kind == deal ? true : nil)
        }
        setValue(ScriptedStateName.dealLastDate, deal == nil ? nil : clock.map {
            Self.dateNumber(of: $0) + 1
        })
    }

    /// The mark holds through the day after it was set. The game adds the day without a step
    /// to the next month, so a mark of a month's last day ends at the next midnight.
    public func deal(on clock: GameClock?) -> PlayerDeal? {
        guard let deal = PlayerDeal.allCases.first(where: { flag($0.rawValue) == true })
        else { return nil }
        if let clock, let last = value(ScriptedStateName.dealLastDate) {
            guard Self.dateNumber(of: clock) <= last else { return nil }
        }
        return deal
    }

    /// A date as one number that grows with it, such as 2010817. A `Float` holds it exactly.
    private static func dateNumber(of clock: GameClock) -> Float {
        Float((clock.year * 100 + clock.month) * 100 + clock.day)
    }
}

nonisolated extension ConditionFunctionsScriptState {
    static func installPlayerDeals(_ registry: inout ConditionFunctionRegistry) {
        let indexes: [(index: UInt16, deal: PlayerDeal)] = [(116, .intimidated), (402, .bribed)]
        for (index, deal) in indexes {
            let name = "Is\(deal.rawValue.capitalized)byPlayer"
            registry.register(ConditionFunction(index: index, name: name) { call in
                call.referenceKey().flatMap { key in
                    scriptState(call, of: key).map {
                        ConditionFunctions.isTrue($0.deal(on: call.context.clock) == deal)
                    }
                }
            })
        }
    }
}
