// Perception on the real install: the shipped detection GMSTs, and a Whiterun
// guard that notices a player walking toward it over the real city geometry.

import Foundation
import Metal
import OpenSkyCells
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
@testable import OpenSkyPhysics
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu))
@MainActor
struct PerceptionRealDataTests {
    /// How far out the approach starts and how far each stride carries it,
    /// world units. Twenty-eight strides from 2800 units closes to inside a
    /// guard's own reach.
    private static let approachStart: Float = 2800
    private static let approachStride: Float = 100
    /// Fixed steps spent standing at each stride, which is what turns an
    /// approach into a sequence of states rather than one jump.
    private static let stepsPerStride = 20
    /// The detection settings `Skyrim.esm` sets, which the report lists first.
    private static let loadOrderSettingCount = 24

    // MARK: - Provenance

    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func everyVanillaDetectionSettingResolvesFromTheLoadOrder() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let settings = DetectionSettings.resolve(
            store: GameSettingLoader.load(root: root)
        )
        // The load-order settings must come from a plugin, not from the
        // fallback: a fallback here would mean the formula is running on
        // numbers this install does not actually carry.
        let vanilla = settings.report.prefix(Self.loadOrderSettingCount)
        for row in vanilla {
            let source = row.setting.source.lowercased()
            #expect(
                source.hasSuffix(".esm") || source.hasSuffix(".esp"),
                Comment(rawValue: "\(row.editorID) fell back to \(row.setting.source)")
            )
        }
        // And the values are the ones the formula was written against.
        #expect(settings.sneakBaseValue.value == -15)
        #expect(settings.maxDistance.value == 2500)
        #expect(settings.exteriorDistanceMult.value == 2.1)
        #expect(settings.soundLosMult.value == 0.3)
        // Each setting after them names a plugin, or says that it is a fallback.
        for row in settings.report.dropFirst(Self.loadOrderSettingCount) {
            let source = row.setting.source
            #expect(
                source.lowercased().hasSuffix(".esm")
                    || ["CK wiki default", "OpenSky constant"].contains(source),
                Comment(rawValue: "\(row.editorID) comes from \(source)")
            )
        }
        for row in settings.report {
            print(
                "[INFO] detection \(row.editorID) = \(row.setting.value) "
                    + "[\(row.setting.source)]"
            )
        }
    }

    // MARK: - The guard

    @Test(.enabled(if: RealDataEnvironment.canRender))
    func aWhiterunGuardDetectsTheApproachingPlayer() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let scene = try WhiterunGuardFixture.buildCell(
            root: root, device: #require(RealDataEnvironment.device)
        )
        let file = try ESMFile(url: root.dataURL.appending(path: "Skyrim.esm"))
        let located = try #require(
            WhiterunGuardFixture.locate(
                in: scene, templates: WhiterunGuardFixture.templates(root: root)
            ),
            Comment(
                rawValue: "no \(WhiterunGuardFixture.editorIDPrefix) ACHR in "
                    + "\(WhiterunGuardFixture.worldspace) "
                    + "(\(WhiterunGuardFixture.cell.x),\(WhiterunGuardFixture.cell.y))"
            )
        )
        #expect(!scene.staticCollision.shapes.isEmpty)

        let observer = PerceptionObserver(
            key: located.key,
            feet: located.actor.placement.position,
            facing: located.actor.placement.rotation.z,
            isExterior: true,
            name: located.editorID
        )
        let world = FakePerceptionWorld(observers: [observer])
        world.blocked = WhiterunGuardFixture.blockedPredicate(against: scene.staticCollision)
        let runtime = PerceptionRuntime(
            settings: DetectionSettings.resolve(
                store: GameSettingLoader.load(root: root, baseFile: file)
            ),
            world: world
        )

        let startedAt = DispatchTime.now().uptimeNanoseconds
        let walk = Self.approach(runtime: runtime, world: world, observer: observer)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - startedAt) / 1_000_000

        // The states arrive in order and end in detection. Only the order is
        // pinned, not the exact stride each transition falls on: that depends
        // on where the guard is standing, and this test is evidence that the
        // pass works on real geometry rather than a second copy of the
        // synthetic thresholds.
        #expect(walk.states == [.unaware, .detected])
        let final = runtime.state(observer: located.key, target: .player)
        #expect(final.lastKnownPosition != nil)
        #expect(final.hasLineOfSight)
        let order = walk.states.map(\.rawValue).joined(separator: " -> ")
        let position = "(\(observer.feet.x), \(observer.feet.y), \(observer.feet.z))"
        print("[INFO] \(located.editorID) (\(located.key)) at \(position)")
        print(
            "[INFO] states \(order) over \(Self.approachStart) units, "
                + "\(runtime.lineOfSightQueryCount) rays, \(elapsed) ms offscreen"
        )
        print("[INFO] DetectionStatsLabel: \(walk.lastLine)")
    }

    // MARK: - The approach

    /// Walks the target in along the guard's facing, returning the distinct
    /// states it passed through and the last readout line.
    private static func approach(
        runtime: PerceptionRuntime,
        world: FakePerceptionWorld,
        observer: PerceptionObserver
    ) -> (states: [DetectionState], lastLine: String) {
        let heading = SIMD3<Float>(observer.heading.x, observer.heading.y, 0)
        var states: [DetectionState] = []
        var lastLine = ""
        var distance = approachStart
        while distance > 0 {
            world.targets = [PerceptionTarget(
                key: .player,
                feet: observer.feet + heading * distance,
                gait: .walk,
                name: "Player"
            )]
            for _ in 0 ..< stepsPerStride {
                runtime.advance(by: PerceptionRuntime.fixedStepSeconds)
            }
            let pair = runtime.state(observer: observer.key, target: .player)
            if states.last != pair.state {
                states.append(pair.state)
            }
            lastLine = runtime.readout().pairs.first?.summaryLine ?? lastLine
            distance -= approachStride
        }
        return (states, lastLine)
    }
}
