// The extra data a mesh carries for the cell build, read once per path.

import Foundation
import Metal
import OpenSkyAssetCache
import OpenSkyFormatsCore
public import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkyRenderResources
public import simd

/// Where a light's model hangs in a hand, and where it shines.
nonisolated public struct LightModelNodes: Equatable, Sendable {
    /// The skeleton node its `Prn` names.
    public let parentBone: String?
    /// The `AttachLight` node in the model's space; the root when the model has none.
    public let light: float4x4
    /// The light's node and the nodes above it, lowercased, the nearest first.
    public let chain: [String]

    public init(parentBone: String?, light: float4x4, chain: [String] = []) {
        self.parentBone = parentBone
        self.light = light
        self.chain = chain
    }

    /// The light's node after the model's nodes moved by `deltas`.
    public func light(movedBy deltas: [String: float4x4]) -> float4x4 {
        ParticleSimulator.delta(of: chain, in: deltas) * light
    }
}

/// What a mesh carries besides its shapes: the behaviour project it names, its
/// furniture markers, its add-on nodes, and the bone a rigid part rides.
nonisolated public final class MeshExtraData {
    let fileSystem: any GameFileSource
    /// The behaviour project each object mesh names; nil inside means none.
    var behaviorProjects: [String: String?] = [:]
    /// The furniture markers of each furniture mesh read so far.
    var furnitureMarkerSets: [String: [NIFFurnitureMarker]] = [:]
    var addOnNodeSets: [String: [NIFAddOnNode]] = [:]
    /// The meshes whose `BSXFlags` say that they hold add-on nodes, by path.
    var addOnFlags: [String: Bool] = [:]
    /// The nodes of each light model; nil inside means the file does not load.
    var lightNodeSets: [String: LightModelNodes?] = [:]

    /// The widest declination variation of each model's emitters; nil inside means none.
    var declinationVariations: [String: Float?] = [:]

    init(fileSystem: any GameFileSource) {
        self.fileSystem = fileSystem
    }

    static func meshKey(for path: String) throws -> String {
        guard let normalized = attempt({ try VirtualFileSystem.normalize(path) }) else {
            throw MeshLibraryError.fileNotFound(path: path)
        }
        return normalized.hasPrefix("meshes\\") ? normalized : "meshes\\" + normalized
    }

    func meshKey(for path: String) throws -> String {
        try Self.meshKey(for: path)
    }

    /// The behaviour project an object mesh names, or nil. Each path is read once.
    public func behaviorProjectPath(forPath path: String) -> String? {
        guard let pathKey = attempt({ try meshKey(for: path) }) else { return nil }
        if let known = behaviorProjects[pathKey] {
            return known
        }
        let project = attempt { try fileSystem.contents(forPath: pathKey) }
            .flatMap { element in attempt { try NIFFile(data: element) } }
            .flatMap(NIFBehaviorGraphExtraData.projectPath(in:))
        behaviorProjects[pathKey] = .some(project)
        return project
    }

    /// The furniture markers a mesh holds. Each path is read once.
    public func furnitureMarkers(forPath path: String) -> [NIFFurnitureMarker] {
        guard let pathKey = attempt({ try meshKey(for: path) }) else { return [] }
        if let known = furnitureMarkerSets[pathKey] {
            return known
        }
        let markers = attempt { try fileSystem.contents(forPath: pathKey) }
            .flatMap { element in attempt { try NIFFile(data: element) } }
            .map(NIFFurnitureMarker.markers(in:)) ?? []
        furnitureMarkerSets[pathKey] = markers
        return markers
    }

    /// The add-on nodes a mesh holds. Each path is read once.
    public func addOnNodes(forPath path: String) -> [NIFAddOnNode] {
        guard let pathKey = attempt({ try meshKey(for: path) }) else { return [] }
        if let known = addOnNodeSets[pathKey] {
            return known
        }
        let nodes = attempt { try fileSystem.contents(forPath: pathKey) }
            .flatMap { element in attempt { try NIFFile(data: element).addOnNodes() } } ?? []
        addOnNodeSets[pathKey] = nodes
        return nodes
    }

    /// Whether the mesh's `BSXFlags` say that it holds add-on nodes. Each path is read once.
    public func flagsAddOns(forPath path: String) -> Bool {
        guard let pathKey = attempt({ try meshKey(for: path) }) else { return false }
        if let known = addOnFlags[pathKey] {
            return known
        }
        let flagged = attempt { try fileSystem.contents(forPath: pathKey) }
            .flatMap { element in attempt { try NIFFile(data: element).flagsAddOns } } ?? false
        addOnFlags[pathKey] = flagged
        return flagged
    }

    /// The nodes of a light's model, or nil for a file that does not load. Each path is read
    /// once.
    public func lightNodes(forPath path: String) -> LightModelNodes? {
        guard let pathKey = attempt({ try meshKey(for: path) }) else { return nil }
        if let known = lightNodeSets[pathKey] {
            return known
        }
        let nodes = attempt { try fileSystem.contents(forPath: pathKey) }
            .flatMap { element in attempt { try NIFFile(data: element) } }
            .flatMap { file in
                attempt { try file.nodeHierarchy() }.map { hierarchy in
                    LightModelNodes(
                        parentBone: NIFStringExtraData.parentBone(in: file),
                        light: hierarchy.transform(ofNode: NIFNodeHierarchy.lightNodeName)
                            ?? matrix_identity_float4x4,
                        chain: hierarchy.chain(toNode: NIFNodeHierarchy.lightNodeName)
                    )
                }
            }
        lightNodeSets[pathKey] = .some(nodes)
        return nodes
    }

    /// The widest declination variation among a model's particle emitters, in radians, or nil
    /// for a model without one. Each path is read once.
    public func widestDeclinationVariation(forPath path: String) -> Float? {
        guard let pathKey = attempt({ try meshKey(for: path) }) else { return nil }
        if let known = declinationVariations[pathKey] {
            return known
        }
        let systems = attempt { try fileSystem.contents(forPath: pathKey) }
            .flatMap { element in attempt { try NIFFile(data: element).particleSystems() } } ?? []
        let widest = systems.flatMap(\.emitters).map(\.declinationVariation).max()
        declinationVariations[pathKey] = .some(widest)
        return widest
    }

    /// The bone a rigid mesh names to ride, or nil for a skinned mesh.
    static func parentBone(of file: NIFFile?) -> String? {
        file.flatMap { file in
            file.blocks.contains { $0.typeName.hasSuffix("SkinInstance") }
                ? nil : NIFStringExtraData.parentBone(in: file)
        }
    }

    static func riding(
        _ model: Model, bone: String, skeleton: ActorSkeletonAsset?
    ) -> Model {
        RigidAttachment.skinned(
            model,
            to: bone,
            restTransform: skeleton?.skeleton.transform(forBoneNamed: bone)
                ?? matrix_identity_float4x4,
            actorHasBone: { skeleton?.skeleton.transform(forBoneNamed: $0) != nil }
        )
    }
}
