// Particle arrays on an effect's target: the art's array emitters birth on the target's
// nodes (docs/skyrim/formats/art-objects.md#particle-arrays).

import OpenSkyFormatsMesh
public import OpenSkyGameData
import OpenSkyRendering

extension EffectsCoordinator {
    /// `sParticleArrayAttachExcludeList`, read from the game settings.
    public var particleArraySettings: ParticleArraySettings {
        get { drawing.arraySettings }
        set { drawing.arraySettings = newValue }
    }

    /// The live source lines of the target `anchor` hangs on. The walk starts at the parent
    /// of the attach node: the hand bone for art at a magic node, and above the model's
    /// root, so every node, for art on the whole actor.
    static func arrayTargets(
        of anchor: EffectAnchor, walk: ParticleArrayWalk, world: (any EffectsWorld)?
    ) -> [ParticleArraySegment] {
        guard
            let owner = anchor.owner,
            let nodes = world?.effectBoneSegments(of: owner)?.nodes
        else { return [] }
        let attachNode: String? = switch anchor {
        case let .node(_, name): name
        case .weapon: EffectAnchor.weaponNode
        default: nil
        }
        guard let attachNode else { return walk.segments(of: nodes, from: nil) }
        guard let index = nodes.index(of: attachNode) else { return [] }
        let parent = nodes.parents[index]
        return walk.segments(of: nodes, from: parent >= 0 ? parent : index)
    }
}
