// The `console` commands: run a line in the developer console and show or hide its
// window. See docs/opensky/tools/game-console.md.

import Foundation

extension AgentCommandRouter {
    func routeConsole(
        _ command: String, args: AgentArguments, now: Double
    ) throws(AgentFailure) -> AgentHandling {
        guard let console else {
            throw AgentFailure(.notReady, "this app has no developer console")
        }
        switch command {
        case "console.open":
            console.show()
            return .done(.success(["shown": true]))
        case "console.close":
            console.hide()
            return .done(.success(["shown": false]))
        case "state.console":
            let limit = try args.optionalInt("limit") ?? 50
            return .done(.success(console.snapshot(limit: limit)))
        case "console.run":
            let id = try console.submit(args.string("line"), now: now)
            return .waiting(AgentWait { [weak console] clock in
                guard let console else {
                    return .done(.failure(AgentFailure(.notReady, "the console closed")))
                }
                console.poll(now: clock)
                guard let result = console.result(of: id) else { return .wait }
                let lines: AgentJSON = .array(result.lines.map { .string($0) })
                return .done(.success(["ok": .bool(result.ok), "lines": lines]))
            })
        default:
            throw AgentFailure(.unknownCommand, "unknown console command: \(command)")
        }
    }
}
