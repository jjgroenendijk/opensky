// `openskycli game run` scripts: one request per line, as JSON, with an
// optional `expect` object checked against the reply's result, and an optional
// `until` check that repeats the request (docs/opensky/tools/game-commands.md#scripts).

import Foundation

nonisolated public struct AgentScriptStep: Equatable, Sendable {
    public var lineNumber: Int
    public var request: AgentRequest
    /// Dotted result paths and the value each must hold.
    public var expect: [String: AgentJSON]
    /// Sent after each run of `request`; the step repeats until it passes.
    public var until: AgentScriptCheck?

    public init(
        lineNumber: Int,
        request: AgentRequest,
        expect: [String: AgentJSON] = [:],
        until: AgentScriptCheck? = nil
    ) {
        self.lineNumber = lineNumber
        self.request = request
        self.expect = expect
        self.until = until
    }
}

/// A read that ends a repeated step once its result meets `expect`.
nonisolated public struct AgentScriptCheck: Equatable, Sendable {
    public var request: AgentRequest
    public var expect: [String: AgentJSON]
    /// The step runs at most this many times.
    public var times: Int

    public init(request: AgentRequest, expect: [String: AgentJSON], times: Int) {
        self.request = request
        self.expect = expect
        self.times = times
    }
}

nonisolated public enum AgentScript {
    /// Two numbers this close count as equal, so a float round trip passes.
    static let numberTolerance = 1e-4

    /// Blank lines and lines starting with `#` are skipped.
    public static func parse(_ text: String) throws(AgentFailure) -> [AgentScriptStep] {
        var steps: [AgentScriptStep] = []
        for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
        {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let number = index + 1
            let object: AgentJSON
            do {
                object = try JSONDecoder().decode(AgentJSON.self, from: Data(line.utf8))
            } catch {
                throw AgentFailure(.malformedRequest, "line \(number): not a JSON object")
            }
            guard let command = object["command"]?.stringValue else {
                throw AgentFailure(.malformedRequest, "line \(number): no command")
            }
            let args = object["args"]?.objectValue ?? [:]
            let expect = object["expect"]?.objectValue ?? [:]
            let request = AgentRequest(id: steps.count + 1, command: command, args: args)
            let until = try object["until"].map { value throws(AgentFailure) in
                try check(value, line: number)
            }
            steps.append(AgentScriptStep(
                lineNumber: number, request: request, expect: expect, until: until
            ))
        }
        return steps
    }

    static let maximumRepeats = 10000

    private static func check(_ value: AgentJSON, line: Int) throws(AgentFailure)
        -> AgentScriptCheck
    {
        guard let command = value["command"]?.stringValue else {
            throw AgentFailure(.malformedRequest, "line \(line): until has no command")
        }
        guard let times = value["times"]?.intValue, (1 ... maximumRepeats).contains(times) else {
            throw AgentFailure(
                .malformedRequest, "line \(line): until needs times, 1 to \(maximumRepeats)"
            )
        }
        let request = AgentRequest(
            id: 0, command: command, args: value["args"]?.objectValue ?? [:]
        )
        return AgentScriptCheck(
            request: request, expect: value["expect"]?.objectValue ?? [:], times: times
        )
    }

    /// The expectations `result` does not meet, one message each. A wanted value may be
    /// an object of tests instead: `{">=": 160}`, `{"<=": 2}`, `{"!=": null}`, or
    /// `{"contains": 40}` for an array or a string.
    public static func mismatches(
        of result: AgentJSON?,
        against expect: [String: AgentJSON]
    ) -> [String] {
        expect.keys.sorted().compactMap { path in
            let wanted = expect[path] ?? .null
            let actual = result?.value(atPath: path)
            guard let actual, matches(actual, wanted) else {
                let got = actual.map(describe) ?? "nothing"
                return "\(path): expected \(describe(wanted)), got \(got)"
            }
            return nil
        }
    }

    /// One script line for a request, so a session can be recorded and replayed.
    public static func line(for request: AgentRequest) -> String {
        var fields: [String: AgentJSON] = ["command": .string(request.command)]
        if !request.args.isEmpty {
            fields["args"] = .object(request.args)
        }
        return AgentLineCodec.text(AgentJSON.object(fields)) + "\n"
    }

    private static func matches(_ actual: AgentJSON, _ wanted: AgentJSON) -> Bool {
        if
            case let .object(tests) = wanted, !tests.isEmpty,
            tests.keys.allSatisfy(testNames.contains)
        {
            return tests.allSatisfy { passes(actual, $0.key, $0.value) }
        }
        if
            let lhs = actual.doubleValue, let rhs = wanted.doubleValue,
            case .number = wanted
        {
            return abs(lhs - rhs) <= numberTolerance
        }
        return actual == wanted
    }

    private static let testNames: Set = [">=", "<=", "!=", "contains"]

    private static func passes(_ actual: AgentJSON, _ test: String, _ value: AgentJSON) -> Bool {
        switch test {
        case ">=", "<=":
            guard let lhs = actual.doubleValue, let rhs = value.doubleValue else { return false }
            return test == ">=" ? lhs >= rhs - numberTolerance : lhs <= rhs + numberTolerance
        case "!=":
            return !matches(actual, value)
        default:
            if case let .array(items) = actual {
                return items.contains { matches($0, value) }
            }
            if let text = actual.stringValue, let part = value.stringValue {
                return text.contains(part)
            }
            return false
        }
    }

    private static func describe(_ value: AgentJSON) -> String {
        AgentLineCodec.text(value)
    }
}
