// Steps every actor behavior graph of the install, fires each event the graph
// declares, and sorts the generator and modifier classes the data uses into done,
// left, and never reached. `openskycli gaps` prints it. Class names and counts only.

import Foundation
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyGameData

nonisolated public struct BehaviorGapSweep {
    public static let actorsPrefix = "meshes\\actors\\"
    static let idleUpdates = 30
    static let updatesPerEvent = 3
    static let timestep: Float = 1.0 / 30.0

    /// Node class -> objects of it in the swept graphs.
    private(set) var classCounts: [String: Int] = [:]
    /// Node class -> the first graph file that holds it, so a row can say where to look.
    private(set) var classFiles: [String: String] = [:]
    private(set) var reachedClasses: Set<String> = []
    public private(set) var tally = BehaviorTally(nameLimit: 4096)
    public private(set) var graphCount = 0
    public private(set) var eventsFired = 0
    public private(set) var failures: [String] = []
    /// Lowercased clip names a graph asked for that its character does not list.
    public private(set) var unlistedClips: Set<String> = []
    /// File sets whose skeleton is missing or does not load.
    public private(set) var foldersWithoutSkeleton: [String] = []

    /// The character properties of the file set being swept.
    private var properties = BehaviorCharacterProperties.empty

    public init() {}

    /// A class the evaluator runs as a node, by Havok's naming.
    static func isNodeClass(_ name: String) -> Bool {
        name.hasSuffix("Generator") || name.hasSuffix("Modifier")
            || name == "hkbStateMachine" || name == "hkbModifierList"
    }

    // MARK: - Classification

    /// Node class -> why the evaluator does not fully run it. The first reason wins.
    var gapReasons: [String: String] {
        let gaps = tally.unevaluatedGenerators.keys.map { ($0, "not evaluated") }
            + tally.passthroughModifiers.keys.map { ($0, "passed through") }
            + tally.undecodableObjects.keys.map { ($0, "not decoded") }
        var reasons: [String: String] = [:]
        for (name, reason) in gaps where reasons[name] == nil {
            reasons[name] = reason
        }
        return reasons
    }

    /// Node classes with a gap, with the objects of each in the data.
    public var leftClasses: [(name: String, count: Int)] {
        Self.ranked(gapReasons.map { ("\($0.key) (\($0.value))", classCounts[$0.key] ?? 0) })
    }

    /// Node classes reached with no gap noted.
    public var doneClasses: [String] {
        reachedClasses.subtracting(gapReasons.keys).sorted()
    }

    /// Node classes in the data that no update reached, so nothing is known of them.
    public var unreachedClasses: [(name: String, count: Int)] {
        let reasons = gapReasons
        return Self.ranked(classCounts.filter {
            !reachedClasses.contains($0.key) && reasons[$0.key] == nil
        }.map { ("\($0.key) (\(classFiles[$0.key] ?? "?"))", $0.value) })
    }

    private static func ranked(_ rows: [(String, Int)]) -> [(name: String, count: Int)] {
        rows.map { (name: $0.0, count: $0.1) }
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }

    // MARK: - Running

    /// Every behavior file under `meshes\actors\`, each set with its own skeleton
    /// and clips.
    public static func run(fileSystem: VirtualFileSystem) -> BehaviorGapSweep {
        var sweep = BehaviorGapSweep()
        let paths = fileSystem.archiveEntries().map(\.path).filter { $0.hasPrefix(actorsPrefix) }
        for set in fileSets(in: paths) {
            guard let skeleton = set.skeleton.flatMap({ loadSkeleton($0, fileSystem) }) else {
                sweep.foldersWithoutSkeleton.append(set.name)
                continue
            }
            let clips = InstallBehaviorClipSource(fileSystem: fileSystem, files: set)
            sweep.properties = set.character.flatMap { loadProperties($0, fileSystem) } ?? .empty
            for path in set.behaviors {
                do {
                    try sweep.step(path, fileSystem: fileSystem, skeleton: skeleton, clips: clips)
                } catch {
                    sweep.failures.append("\(path): \(error)")
                }
            }
            sweep.unlistedClips.formUnion(clips.unlistedNames)
        }
        return sweep
    }

    private mutating func step(
        _ path: String,
        fileSystem: VirtualFileSystem,
        skeleton: BehaviorSkeleton,
        clips: InstallBehaviorClipSource
    ) throws {
        let objectGraph =
            try HKXObjectGraph(file: HKXFile(data: fileSystem.contents(forPath: path)))
        guard let graph = HKBBehaviorGraph.graphs(in: objectGraph).first else { return }
        graphCount += 1
        for name in objectGraph.objectRefs.compactMap(\.className) where Self.isNodeClass(name) {
            classCounts[name, default: 0] += 1
            if classFiles[name] == nil {
                classFiles[name] = path
            }
        }
        let instance = BehaviorGraphInstance(
            graph: graph, in: objectGraph, skeleton: skeleton, clips: clips, tallyNameLimit: 4096
        )
        let source = HKXBehaviorObjectSource(graph: objectGraph)
        instance.characterProperties = properties
        instance.references = InstallBehaviorReferenceSource(fileSystem: fileSystem, rootPath: path)
        let initial = instance.variables
        instance.activate()
        update(instance, times: Self.idleUpdates, source: source)
        let events = instance.events.names.compactMap(\.self)
        for name in events where instance.raiseEvent(named: name) {
            eventsFired += 1
            update(instance, times: Self.updatesPerEvent, source: source)
        }
        // A state that one event leaves before the next reaches it, such as the turn from
        // standing, is reached from a fresh start, variables included, instead.
        for name in events {
            instance.deactivate()
            instance.restoreVariables(initial)
            instance.activate()
            update(instance, times: Self.idleUpdates, source: source)
            if instance.raiseEvent(named: name) {
                update(instance, times: Self.updatesPerEvent, source: source)
            }
        }
        // No event sets the perspective; the first-person graph holds both branches.
        if let perspective = initial.value(of: Self.perspectiveVariable) {
            instance.deactivate()
            instance.restoreVariables(initial)
            instance.activate()
            _ = instance.setVariable(
                .int(perspective.intValue == 0 ? 1 : 0), named: Self.perspectiveVariable
            )
            update(instance, times: Self.idleUpdates, source: source)
        }
        instance.deactivate()
        tally.merge(instance.tally)
    }

    static let perspectiveVariable = "i1stPerson"

    private mutating func update(
        _ instance: BehaviorGraphInstance, times: Int, source: HKXBehaviorObjectSource
    ) {
        for _ in 0 ..< times {
            // Frees the clips the graph left, so a sweep holds only what it plays.
            (instance.clipSource as? InstallBehaviorClipSource)?.drain()
            _ = instance.update(deltaTime: Self.timestep)
            for target in instance.reachedThisUpdate {
                if let name = source.className(at: target) {
                    reachedClasses.insert(name)
                }
            }
        }
    }

    /// The archive paths of the clips the set's character file lists; none without one.
    public static func listedClipPaths(
        of files: BehaviorFileSet, in fileSystem: any GameFileSource
    ) -> [String] {
        guard
            let path = files.character,
            let data = attempt({ try fileSystem.contents(forPath: path) }),
            let graph = attempt({ try HKXObjectGraph(file: HKXFile(data: data)) }),
            let character = BehaviorProjectAsset.character(in: graph)
        else { return [] }
        return BehaviorProjectAsset.listedClipPaths(of: character, folder: files.folder)
    }

    private static func loadProperties(
        _ path: String, _ fileSystem: VirtualFileSystem
    ) -> BehaviorCharacterProperties? {
        guard
            let data = attempt({ try fileSystem.contents(forPath: path) }),
            let graph = attempt({ try HKXObjectGraph(file: HKXFile(data: data)) }),
            let character = BehaviorProjectAsset.character(in: graph)
        else { return nil }
        return BehaviorCharacterProperties(character: character, in: graph)
    }

    private static func loadSkeleton(
        _ path: String,
        _ fileSystem: VirtualFileSystem
    ) -> BehaviorSkeleton? {
        guard
            let data = attempt({ try fileSystem.contents(forPath: path) }),
            let file = attempt({ try HKXFile(data: data) }),
            let skeletons = attempt({ try HKASkeleton.skeletons(in: file) }),
            let rig = skeletons.first
        else {
            return nil
        }
        return BehaviorSkeleton(rig, ragdoll: skeletons.dropFirst().first)
    }
}
