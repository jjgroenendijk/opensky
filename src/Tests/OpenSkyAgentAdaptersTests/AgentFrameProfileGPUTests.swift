// A frame profile recording through the agent adapter, started and stopped on a real
// renderer, and the file it writes.

import Foundation
import Metal
@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyDiagnostics
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionTesting
import OpenSkyTagsTesting
import OpenSkyWorldInterface
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct AgentFrameProfileGPUTests {
    private let host = AgentHost()
    private let world: AgentWorldAdapter

    init() {
        world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
    }

    nonisolated private static var hasMetal4Device: Bool {
        MTLCreateSystemDefaultDevice()?.supportsFamily(.metal4) == true
    }

    private func answer(_ command: AgentDebugCommand) throws -> AgentJSON {
        guard case let .done(.success(answer)) = try world.perform(command) else {
            Issue.record("expected an answer")
            return [:]
        }
        return answer
    }

    @Test(.enabled(if: hasMetal4Device))
    func aRecordingWritesItsFileAndStops() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: 64, height: 64,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        session.gameTimeValue = RendererGameTime()
        session.rendererValue = renderer
        host.gameSession = session
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "AgentFrameProfile-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appending(path: "profile.sqlite").path(percentEncoded: false)

        let started = try answer(.profile(on: true, out: path))
        #expect(started["recording"] == true)
        #expect(started["path"] == .init(path))
        renderer.profiler.beginFrame(number: 0)
        renderer.profiler.measure("simulation") {}
        renderer.profiler.endFrame(gpuMS: nil)
        let stopped = try answer(.profile(on: false, out: nil))
        #expect(stopped["recording"] == false)
        #expect(stopped["frames"] == 1)

        let summary = try FrameProfileReader(url: URL(filePath: path)).summary(FrameProfileFilter())
        #expect(summary.frameCount == 1)
        #expect(summary.rows.contains { $0.path == "simulation" })
        #expect(throws: AgentFailure.self) { try world.perform(.profile(on: true, out: path)) }
    }
}
