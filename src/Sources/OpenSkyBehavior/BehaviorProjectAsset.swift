// The decoded behaviour set of one project: the project file an object mesh or a race
// names, its character file, behaviour graph, rig, and clip list. Decoded off the main
// actor; the main actor only instances it. See docs/skyrim/animation/object-animation.md.

import Foundation
public import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyGameData

nonisolated public enum BehaviorProjectAssetError: Error, Equatable {
    case missing(String)
    case invalid(String)
    case noCharacter(String)
    case noGraph(String)
    case noSkeleton(String)
}

nonisolated public struct BehaviorProjectAsset: Sendable {
    public let projectPath: String
    /// The behaviour file the character names. Behaviour references resolve beside it.
    public let behaviorPath: String
    public let objectGraph: HKXObjectGraph
    public let behavior: HKBBehaviorGraph
    public let skeleton: HKASkeleton
    /// The rig file's second skeleton, the ragdoll's, where it has one.
    public let ragdollSkeleton: HKASkeleton?
    /// The rig's archive path, such as `...\character assets\skeleton.hkx`.
    public let rigPath: String
    /// Archive paths of the clips the character file lists, the only clips its graphs can
    /// play (docs/skyrim/animation/behavior-clips.md).
    public let clipPaths: [String]
    /// The character file's property values, which type 1 bindings read.
    public var characterProperties = BehaviorCharacterProperties.empty

    /// The events the graph declares, in index order. Papyrus sends these by name.
    public var eventNames: [String] {
        (behavior.data?.stringData?.eventNames ?? []).compactMap(\.self)
    }

    /// Project, then its first character, then that character's behaviour and rig.
    /// Each later path is relative to the project's folder.
    public static func load(
        fileSystem: any GameFileSource,
        projectPath: String
    ) throws -> BehaviorProjectAsset {
        let folder = Self.folder(of: projectPath)
        let (characterPath, characterGraph) = try characterFile(
            ofProject: projectPath, fileSystem
        )
        guard
            let character = Self.character(in: characterGraph),
            let behaviorName = character.behaviorFilename,
            let rigName = character.rigName
        else { throw BehaviorProjectAssetError.noCharacter(characterPath) }
        let behaviorPath = join(folder, behaviorName)
        let graph = try read(behaviorPath, fileSystem)
        guard let behavior = HKBBehaviorGraph.graphs(in: graph).first else {
            throw BehaviorProjectAssetError.noGraph(behaviorPath)
        }
        let rigPath = join(folder, rigName)
        let skeletons = attempt { try HKASkeleton.skeletons(in: read(rigPath, fileSystem)) } ?? []
        guard let rig = skeletons.first else {
            throw BehaviorProjectAssetError.noSkeleton(rigPath)
        }
        let listed = listedClipPaths(of: character, folder: folder)
        return BehaviorProjectAsset(
            projectPath: projectPath,
            behaviorPath: behaviorPath,
            objectGraph: graph,
            behavior: behavior,
            skeleton: rig,
            ragdollSkeleton: skeletons.dropFirst().first,
            rigPath: rigPath,
            clipPaths: listed,
            characterProperties: BehaviorCharacterProperties(
                character: character, in: characterGraph
            )
        )
    }

    /// The archive path of the project's root behaviour, without decoding the graph.
    public static func rootBehaviorPath(
        fileSystem: any GameFileSource, projectPath: String
    ) throws -> String {
        let (path, graph) = try characterFile(ofProject: projectPath, fileSystem)
        guard let behaviorName = character(in: graph)?.behaviorFilename else {
            throw BehaviorProjectAssetError.noCharacter(path)
        }
        return join(folder(of: projectPath), behaviorName)
    }

    /// The first character file the project names.
    private static func characterFile(
        ofProject projectPath: String, _ fileSystem: any GameFileSource
    ) throws -> (path: String, graph: HKXObjectGraph) {
        let project = try objects(projectPath, fileSystem) { graph in
            graph.objects(ofClass: HKBProjectData.className).lazy
                .compactMap { HKBProjectData.decode(at: target($0), in: graph) }.first
        }
        guard let name = project?.characterFilenames.compactMap(\.self).first
        else { throw BehaviorProjectAssetError.noCharacter(projectPath) }
        let path = join(folder(of: projectPath), name)
        return try (path, read(path, fileSystem))
    }

    /// The rig as a behaviour graph poses it, with its ragdoll bones.
    public var behaviorSkeleton: BehaviorSkeleton {
        BehaviorSkeleton(skeleton, ragdoll: ragdollSkeleton)
    }

    /// The first `hkbCharacterData` of a character file.
    public static func character(in graph: HKXObjectGraph) -> HKBCharacterData? {
        graph.objects(ofClass: HKBCharacterData.className).lazy
            .compactMap { HKBCharacterData.decode(at: target($0), in: graph) }.first
    }

    public static func folder(of path: String) -> String {
        guard let cut = path.lastIndex(of: "\\") else { return "" }
        return String(path[..<cut])
    }

    /// The archive paths of the clips `character` lists, each relative to `folder`.
    public static func listedClipPaths(of character: HKBCharacterData, folder: String)
        -> [String]
    {
        character.animationNames.compactMap(\.self).map { join(folder, $0) }
    }

    /// The archive paths of the clips the graph plays without a list entry, each relative to
    /// the project's folder. Actors get none of them
    /// (docs/skyrim/animation/clip-loading.md).
    var unlistedClipPaths: [String] {
        var names = Set(clipPaths.map(InstallBehaviorClipSource.key))
        return objectGraph.objects(ofClass: HKBClipGenerator.className).compactMap {
            HKBClipGenerator.decode(at: Self.target($0), in: objectGraph)?.animationName
        }.filter {
            !$0.isEmpty && names.insert(InstallBehaviorClipSource.key($0)).inserted
        }.map { Self.join(Self.folder(of: projectPath), $0) }
    }

    static func clipPaths(_ paths: [String], in folder: String) -> [String] {
        paths.filter { $0.hasPrefix(folder) && $0.hasSuffix(".hkx") }
    }

    /// `folder\name`, with forward slashes turned, the case folded, and `.` and `..` resolved.
    /// A `..` above the archive root stays, so the file system rejects the path.
    public static func join(_ folder: String, _ name: String) -> String {
        let relative = name.replacingOccurrences(of: "/", with: "\\").lowercased()
        let joined = folder.isEmpty ? relative : folder + "\\" + relative
        var parts: [Substring] = []
        for part in joined.split(separator: "\\", omittingEmptySubsequences: false) {
            switch part {
            case ".": continue
            case ".." where parts.last.map { $0 != ".." } ?? false: parts.removeLast()
            default: parts.append(part)
            }
        }
        return parts.joined(separator: "\\")
    }

    private static func target(_ object: HKXObjectRef) -> HKXPointerTarget {
        HKXPointerTarget(sectionIndex: object.sectionIndex, dataOffset: object.dataOffset)
    }

    private static func objects<Value>(
        _ path: String,
        _ fileSystem: any GameFileSource,
        decode: (HKXObjectGraph) -> Value?
    ) throws -> Value? {
        try decode(read(path, fileSystem))
    }

    /// A packfile or a tagfile. A set that ships as tagfiles still names its files
    /// `.hkx`, so a missing `.hkx` is retried as `.hkt`.
    private static func read(
        _ path: String,
        _ fileSystem: any GameFileSource
    ) throws -> HKXObjectGraph {
        let data = attempt { try fileSystem.contents(forPath: path) }
            ?? tagfilePath(path)
            .flatMap { element in attempt { try fileSystem.contents(forPath: element) } }
        guard let data else { throw BehaviorProjectAssetError.missing(path) }
        guard let graph = attempt({ try HKXObjectGraph.decode(data) }) else {
            throw BehaviorProjectAssetError.invalid(path)
        }
        return graph
    }

    static func tagfilePath(_ path: String) -> String? {
        path.hasSuffix(".hkx") ? String(path.dropLast(4)) + ".hkt" : nil
    }
}
