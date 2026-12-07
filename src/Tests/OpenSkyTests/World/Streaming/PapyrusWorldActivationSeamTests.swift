// The multicast interaction seam end to end: a real `CellStreamer` raycast
// activation reaches both the engine's own subscriber and the Papyrus world
// bridge.

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyPlayer
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyWorld
import OpenSkyWorldFixtures
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PapyrusWorldActivationSeamTests {
    private static let doorID: UInt32 = 0x21

    private static func key(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: PapyrusWorldFixture.pluginName, objectID: objectID)
    }

    // MARK: - The multicast seam

    @Test("the interaction event reaches world audio and Papyrus alike")
    func fanOutReachesBothSubscribers() throws {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        let entry = try PapyrusWorldFixture.referenceEntry(
            objectID: Self.doorID, scripts: [.init("DoorScript", properties: [])]
        )
        let session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldActivationFixture.onActivateScript("DoorScript")],
            entries: [entry]
        )
        session.bridge.ports.references = streamer

        // Registered scripts first: the audio step still runs before Papyrus.
        var audible: [InteractionEvent] = []
        streamer.events.onInteraction.register(.scripts) { [weak bridge = session.bridge] event in
            bridge?.activations.handleInteraction(event)
        }
        streamer.events.onInteraction.register(.audio) { audible.append($0) }
        #expect(streamer.events.onInteraction.registeredPhases == [.audio, .scripts])

        let position = CellStreamerFixture.center + SIMD3<Float>(10, 0, 0)
        let placed = PapyrusWorldActivationFixture.interaction(
            reference: Self.doorID,
            action: .activate
        )
        streamer.update(cameraPosition: CellStreamerFixture.center)
        runner.complete(
            CellStreamerFixture.coordinate(0, 0),
            with: .success(CellStreamerFixture.cellScene(
                location: .exterior(CellStreamerFixture.coordinate(0, 0)),
                interactions: [placed.reference: placed],
                staticCollision: CellStreamerFixture.collision(
                    reference: Self.doorID,
                    position: position
                ),
                references: RuntimeReferenceIndex(entries: [entry])
            ))
        )
        let ray = CellStreamerFixture.interactionRay(
            from: CellStreamerFixture.center, to: position
        )
        streamer.update(cameraPosition: CellStreamerFixture.center, interactionRay: ray)
        streamer.update(
            cameraPosition: CellStreamerFixture.center, interactionRay: ray, activate: true
        )

        #expect(audible.count == 1)
        #expect(audible.first?.target.interaction == placed)
        let activation = try #require(session.worldState.component(
            ReferenceActivationState.self, for: Self.key(Self.doorID)
        ))
        #expect(activation.activationCount == 1)
        #expect(activation.lastActivator == ReferenceKey.player)
        // The streamer, not the fixture, attributed the cell this time.
        #expect(session.worldState.dirtyCount(
            in: .exterior(CellStreamerFixture.coordinate(0, 0))
        ) == 1)
        #expect(session.world.eventQueue.contains { $0.functionName == "OnActivate" })
    }
}
