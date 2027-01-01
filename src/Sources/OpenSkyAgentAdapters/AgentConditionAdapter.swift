// `openskycli game state condition`: one condition function, run on a loaded reference
// against the live condition context, the one AI packages and dialogue read.

import Foundation
import OpenSkyAgentControl
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension AgentWorldAdapter {
    func conditionState(_ probe: AgentConditionProbe) throws(AgentFailure) -> AgentJSON {
        try AgentConditionRead(owner: self).conditionState(probe)
    }

    /// The stored index of a function by its Creation Kit name, in any case.
    static func conditionFunctionIndex(named name: String) -> UInt16? {
        AgentConditionRead.conditionFunctionIndex(named: name)
    }

    /// A FormID parameter in hex, as the console takes it; any other as a whole number.
    static func conditionParameter(
        _ text: String, isFormID: Bool
    ) throws(AgentFailure) -> UInt32 {
        try AgentConditionRead.conditionParameter(text, isFormID: isFormID)
    }
}

/// Evaluates one condition function for the agent's `state condition` read.
struct AgentConditionRead {
    let owner: AgentWorldAdapter

    /// Above the highest stored index any table lists, the SKSE ones included.
    private static let lastConditionFunctionIndex: UInt16 = 2048

    func conditionState(_ probe: AgentConditionProbe) throws(AgentFailure) -> AgentJSON {
        let hub = owner.hub
        guard let index = Self.conditionFunctionIndex(named: probe.function) else {
            throw AgentFailure(
                .invalidArgument, "unknown condition function '\(probe.function)'"
            )
        }
        let subject = try resolve(probe.reference)
        let target = try probe.target.map { text throws(AgentFailure) in try resolve(text) }
        // A reference parameter is indexed too, so the function can find a loaded actor.
        // A number or an unloaded form names no loaded reference, and adds nothing.
        let named = [probe.parameter, probe.parameter2]
            .compactMap { $0.flatMap(FormID.init(hexText:)) }
            .compactMap { hub.game.streamer.referenceEntry(formID: $0)?.key }
        var evaluator = ConditionEvaluator(context: owner.game.runtimeState.conditionContext(
            indexing: [subject.key] + (target.map { [$0.key] } ?? []) + named
        ))
        evaluator.context.subject = subject.key
        evaluator.context.target = target?.key
        let function = evaluator.context.functions[index]
        let raw = try probe.parameter.map { text throws(AgentFailure) in
            try Self.conditionParameter(
                text,
                isFormID: function?.parameter1 == .formID
            )
        } ?? 0
        let raw2 = try probe.parameter2.map { text throws(AgentFailure) in
            try Self.conditionParameter(
                text,
                isFormID: function?.parameter2 == .formID
            )
        } ?? 0
        let outcome = evaluator.value(
            of: Condition(probingFunction: index, parameter1: raw, parameter2: raw2)
        )
        var answer: [String: AgentJSON] = [
            "function": .init(ConditionFunctionNames.name(for: index)),
            "ref": .formID(subject.formID.rawValue),
            "value": .null, "failure": .null
        ]
        switch outcome {
        case let .success(value): answer["value"] = .init(value)
        case let .failure(failure): answer["failure"] = .string(String(describing: failure))
        }
        return .object(answer)
    }

    /// A condition also runs on a reference whose cell is not loaded.
    private func resolve(_ text: String) throws(AgentFailure) -> AgentReference {
        let hub = owner.hub
        if
            let formID = FormID(hexText: text),
            hub.game.streamer.referenceEntry(formID: formID) == nil,
            let key = hub.hosts.scripts.bridge?.referenceKey(forFormID: formID),
            hub.game.streamer.pluginPlacement(of: key) != nil
        {
            return AgentReference(key: key, formID: formID)
        }
        return try hub.resolveReference(text)
    }

    static func conditionFunctionIndex(named name: String) -> UInt16? {
        (0 ... lastConditionFunctionIndex).first {
            ConditionFunctionNames.name(for: $0)?.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    static func conditionParameter(
        _ text: String, isFormID: Bool
    ) throws(AgentFailure) -> UInt32 {
        if isFormID {
            if text.caseInsensitiveCompare("player") == .orderedSame {
                return FormID.playerReference.rawValue
            }
            guard let formID = FormID(hexText: text) else {
                throw AgentFailure(.invalidArgument, "param '\(text)' is not a hex FormID")
            }
            return formID.rawValue
        }
        guard let number = Int32(text) else {
            throw AgentFailure(.invalidArgument, "param '\(text)' is not a whole number")
        }
        return UInt32(bitPattern: number)
    }
}
