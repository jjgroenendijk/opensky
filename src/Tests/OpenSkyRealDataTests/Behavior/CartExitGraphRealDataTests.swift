// The cart exit on the real install: a prisoner's exit clip raises the arm event near its
// end, and that event takes the live graph out of the cart state. Asserts on state and
// event names only. See docs/skyrim/world/vehicles.md#how-an-exit-state-ends.

import Foundation
@testable import OpenSkyActorPresentation
@testable import OpenSkyBehavior
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

struct CartExitGraphRealDataTests {
    private static let timestep: Float = 1.0 / 30.0

    /// The quick exit's event reaches a global wildcard two files below the one that holds
    /// `Cart_State`, which does not declare it.
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func theQuickExitLeavesTheCartStateAtOnce() throws {
        let instance = try seatedInstance()
        #expect(instance.raiseEvent(named: "IdleCartExitInstant"))
        // One update enters the state. The next one reads the `IdleStop` that the states above
        // it send on entry, which moves the idle machine on.
        step(instance, seconds: Self.timestep)
        let names = instance.activeStates.compactMap(\.stateName)
        #expect(names.contains("SpecialCartExitIdle"), "\(names)")
        #expect(!names.contains("Cart_State"), "\(names)")
        let fired = step(instance, seconds: 0.5)
        #expect(fired.isSuperset(of: ["ExitCartBegin", "ExitCartEnd"]), "fired: \(fired.sorted())")
    }

    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func aPrisonersExitClipLeavesTheCartState() throws {
        let instance = try seatedInstance()
        #expect(instance.raiseEvent(named: "IdleCartPrisonerCExit"))
        // The clip is 15.67 s long and raises its arm event 0.2 s before the end.
        let fired = step(instance, seconds: 15)
        #expect(states(instance).contains("Cart_State"), "left early: \(states(instance))")
        #expect(!fired.contains("ExitCartEnd"))
        let last = step(instance, seconds: 1.5)
        #expect(last.contains("OffsetBoundStandingCartStart"), "fired: \(last.sorted())")
        #expect(last.contains("ExitCartEnd"), "fired: \(last.sorted())")
        #expect(!states(instance).contains("Cart_State"), "\(states(instance))")
    }

    /// The Nord's live graph, seated in the cart's seat C.
    private func seatedInstance() throws -> BehaviorGraphInstance {
        let root = try #require(RealDataEnvironment.dataRoot)
        let loadOrder = try ActiveLoadOrder.open(root: root).plugins
        var skipped = SkippedRecords()
        let races = loadOrder.decodeRecords(of: "RACE", skipped: &skipped) {
            try Race(record: $0, localized: $1)
        }
        let files = VirtualFileSystem(root: root)
        let race = try #require(races.last { $0.editorID == "NordRace" })
        let model = try #require(race.details.behaviorGraphs.male)
        let asset = try BehaviorProjectAsset.load(
            fileSystem: files, projectPath: ActorGraphCore.projectPath(modelPath: model.path)
        )
        let instance = BehaviorGraphInstance(
            graph: asset.behavior, in: asset.objectGraph,
            skeleton: BehaviorSkeleton(asset.skeleton),
            clips: InstallBehaviorClipSource(
                fileSystem: files, paths: asset.clipPaths
            )
        )
        instance.references = InstallBehaviorReferenceSource(
            fileSystem: files,
            pathsByName: InstallBehaviorReferenceSource.index(files, rootPath: asset.behaviorPath)
        )
        instance.activate()
        // The file starts at 1, and the engine sets 0 on every actor's graph.
        instance.setVariable(.int(0), named: "i1stPerson")
        step(instance, seconds: 0.5)

        #expect(instance.raiseEvent(named: "IdleCartPrisonerCIdle"))
        step(instance, seconds: 1)
        #expect(states(instance).contains("Cart_State"), "\(states(instance))")
        return instance
    }

    @discardableResult
    private func step(_ instance: BehaviorGraphInstance, seconds: Float) -> Set<String> {
        var fired: Set<String> = []
        for _ in 0 ..< Int((seconds / Self.timestep).rounded()) {
            let update = instance.update(deltaTime: Self.timestep)
            fired.formUnion(update.firedEvents.compactMap(\.name))
        }
        return fired
    }

    private func states(_ instance: BehaviorGraphInstance) -> [String] {
        instance.activeStates.prefix(8).compactMap(\.stateName)
    }
}
