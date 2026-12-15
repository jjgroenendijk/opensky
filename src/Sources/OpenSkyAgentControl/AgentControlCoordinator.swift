// Owns the control server and the router, and is polled by the app on the
// main actor. Each connection runs one request at a time, in order.

import Foundation
import OSLog

/// What the server reports about itself.
nonisolated public struct AgentControlSnapshot: Equatable, Sendable {
    public var enabled: Bool
    public var socketPath: String
    public var connections: Int
    public var timeline: AgentTimeline?
}

@MainActor
public final class AgentControlCoordinator {
    private struct Connection {
        var queue: [AgentSocketEvent] = []
        var active: (id: Int, wait: AgentWait)?
    }

    static let recentCommandLimit = 12

    public let router: AgentCommandRouter
    /// The developer console; the app's console window shows it.
    public let console: GameConsole
    public let socketPath: String
    public private(set) var recentCommands: [String] = []
    /// The app's version string for the hello line.
    public var appVersion = "dev"
    /// Host seconds, injectable so a test can move time.
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
    /// Called after the server starts or stops, so the host can start or stop polling.
    private let enabledChanged: (Bool) -> Void

    private var server: AgentSocketServer?
    private var connections: [Int: Connection] = [:]

    /// `world` names the running game's world each time a command needs it, because
    /// the server outlives each game window.
    public init(
        socketPath: String = AgentSocketLocation.path(),
        world: @escaping () -> (any AgentControlWorld)?,
        enabledChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.socketPath = socketPath
        router = AgentCommandRouter(world: world)
        console = GameConsole(router: router)
        router.console = console
        self.enabledChanged = enabledChanged
    }

    public var isEnabled: Bool {
        server != nil
    }

    var connectionCount: Int {
        server?.connectionCount ?? 0
    }

    public func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        defer { enabledChanged(isEnabled) }
        guard enabled else {
            server?.stop()
            server = nil
            connections.removeAll()
            return
        }
        let candidate = AgentSocketServer(path: socketPath)
        do {
            try candidate.start()
            server = candidate
        } catch {
            Self.logger.error("agent socket failed: \(error.message, privacy: .public)")
        }
    }

    var snapshot: AgentControlSnapshot {
        AgentControlSnapshot(
            enabled: isEnabled,
            socketPath: socketPath,
            connections: connectionCount,
            timeline: router.world?.agentTimeline
        )
    }

    /// One pass: accept, read, run queued requests, advance waits, write.
    public func poll() {
        guard let server else { return }
        console.poll(now: now())
        router.pollWorldEvents()
        for event in server.poll() {
            receive(event, server: server)
        }
        for id in connections.keys.sorted() {
            advance(id, server: server)
        }
        if router.consumeQuitRequest() {
            router.world?.quitApplication()
        }
    }

    private func receive(_ event: AgentSocketEvent, server: AgentSocketServer) {
        switch event {
        case let .connected(id):
            connections[id] = Connection()
            server.send(AgentLineCodec.encode(hello()), to: id)
        case let .disconnected(id):
            connections[id] = nil
        case let .line(id, _), let .lineTooLong(id):
            connections[id]?.queue.append(event)
        }
    }

    private func hello() -> AgentHello {
        let status = router.world?.agentStatus
        return AgentHello(
            appVersion: appVersion,
            dataRoot: status?.dataRoot,
            worldReady: status?.worldReady ?? false
        )
    }

    private func advance(_ id: Int, server: AgentSocketServer) {
        guard var connection = connections[id] else { return }
        if let (requestID, wait) = connection.active {
            let step = wait.poll(now())
            for event in step.events {
                server.send(
                    AgentLineCodec.encode(AgentStreamLine(id: requestID, event: event)),
                    to: id
                )
            }
            guard let finish = step.finish else { return }
            reply(requestID, finish, to: id, server: server)
            connection.active = nil
        }
        while connection.active == nil, !connection.queue.isEmpty {
            let event = connection.queue.removeFirst()
            connection.active = start(event, connection: id, server: server)
        }
        connections[id] = connection
    }

    /// Runs one request. Returns the wait when it did not finish at once.
    private func start(
        _ event: AgentSocketEvent,
        connection: Int,
        server: AgentSocketServer
    ) -> (id: Int, wait: AgentWait)? {
        guard case let .line(_, data) = event else {
            let failure = AgentFailure(.malformedRequest, "request line over the size cap")
            reply(0, .failure(failure), to: connection, server: server)
            return nil
        }
        let request: AgentRequest
        do {
            request = try AgentLineCodec.decodeRequest(data)
        } catch {
            reply(0, .failure(error), to: connection, server: server)
            return nil
        }
        record(request.command)
        switch router.handle(request, now: now()) {
        case let .done(result):
            reply(request.id, result, to: connection, server: server)
            return nil
        case let .waiting(wait):
            return (request.id, wait)
        }
    }

    private func reply(
        _ requestID: Int,
        _ result: Result<AgentJSON, AgentFailure>,
        to connection: Int,
        server: AgentSocketServer
    ) {
        let reply = switch result {
        case let .success(value): AgentReply(id: requestID, context: router.context, result: value)
        case let .failure(failure): AgentReply(
                id: requestID,
                context: router.context,
                error: failure
            )
        }
        if case let .failure(failure) = result {
            record("  -> \(failure.code.rawValue)")
        }
        server.send(AgentLineCodec.encode(reply), to: connection)
    }

    private func record(_ line: String) {
        recentCommands.append("\(router.context.frame) \(line)")
        if recentCommands.count > Self.recentCommandLimit {
            recentCommands.removeFirst(recentCommands.count - Self.recentCommandLimit)
        }
    }

    private static let logger = Logger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "AgentControl"
    )
}

extension AgentControlCoordinator {
    /// Runs the console's queued lines while the socket is off.
    public func pollConsole() {
        console.poll(now: now())
    }

    /// Submits a line typed in the console window.
    public func submitConsoleLine(_ line: String) {
        console.submit(line, now: now())
    }

    public var agentControlSnapshot: AgentControlSnapshot {
        snapshot
    }

    public var isAgentSimulationPaused: Bool {
        get { router.world?.agentTimeline.paused ?? false }
        set {
            if newValue {
                router.world?.pauseSimulation()
            } else {
                router.world?.resumeSimulation()
            }
        }
    }

    public func stepAgentSimulation(frames: Int) {
        guard let world = router.world, frames > 0 else { return }
        world.pauseSimulation()
        world.requestSteps(frames, seconds: AgentCommandRouter.defaultStepSeconds, drawn: true)
    }
}
