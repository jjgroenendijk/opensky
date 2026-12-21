// A loaded save in a worldspace no plugin has goes to the fallback spot, and on to the
// fallback cell when that marker is missing too.

import Foundation
@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkySaveInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct AgentTeleportFallbackTests {
    private let host = AgentHost()
    private let world: AgentWorldAdapter
    private let install: TemporaryInstall

    init() throws {
        install = try TemporaryInstall(prefix: "AgentTeleportFallback")
        try ESMFixture.tes4().write(to: install.dataURL.appending(path: "Skyrim.esm"))
        host.dataRoot = install.root
        host.renderer = FakeRendererPort()
        host.fakeVehicleWorld.vehicles = FakeVehiclePort()
        let tamriel = ESMFixture.record(
            "WRLD", formID: 0x3C, data: ESMFixture.field("EDID", ESMFixture.zstring("Tamriel"))
        )
        host.fakeStreamer.placedRecords = try PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Skyrim.esm", ESMFile(
                data: ESMFixture.tes4() + ESMFixture.topGroup("WRLD", contents: tamriel)
            ))])
        )
        world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
    }

    private static func failure(of step: AgentWaitStep) -> AgentErrorCode? {
        if case let .failure(error) = step.finish {
            return error.code
        }
        return nil
    }

    /// A `--ref` that no plugin places fails; the save's fallback goes on to cell 0, 0.
    @Test func aSaveInARemovedWorldspaceDoesNotFailWithoutTheFallbackMarker() async throws {
        defer { try? FileManager.default.removeItem(at: install.installURL) }
        let place = SavePlayerPlace(
            cell: .exterior(CellCoordinate(x: 4, y: 4)), feet: .zero, yaw: 0,
            worldspace: "RemovedModWorld"
        )
        let fallback = try AgentTeleportJob(hub: world.hub, place: place, fallsBack: true)
        host.gameSession = FakeGameSessionPort()
        let reference = try AgentTeleportJob(hub: world.hub, target: .reference("00000999"))
        host.gameSession = nil

        var referenceFailure: AgentErrorCode?
        for _ in 0 ..< 500 where referenceFailure == nil {
            try await Task.sleep(for: .milliseconds(10))
            #expect(Self.failure(of: fallback.wait.poll(0)) == nil)
            referenceFailure = Self.failure(of: reference.wait.poll(0))
        }

        #expect(referenceFailure == .notFound)
        #expect(Self.failure(of: fallback.wait.poll(1)) == nil)
    }
}
