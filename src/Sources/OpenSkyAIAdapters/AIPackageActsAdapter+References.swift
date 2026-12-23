// The references a package act resolves: targets, nearby placed references, and shouts.

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPhysics
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension AIPackageActsAdapter {
    public var references: References {
        References(game: game, packageMoves: packageMoves)
    }

    public struct References {
        let game: any AIPackageActsHost
        let packageMoves: AIPackageMovesAdapter

        public func packageReference(
            _ target: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
        ) -> ReferenceKey? {
            if
                let key = packageMoves.places
                    .packageTargetKey(target, aliasQuest: aliasQuest)
            {
                return key
            }
            switch target.kind {
            case .linkedReference:
                return packageMoves.places.linkedReference(of: actor, keyword: target.value)
            // A reference input never searches: an object ID or object type names no one
            // reference (docs/skyrim/formats/packages.md#procedure-tree).
            case .actor, .unknown:
                return actor
            default:
                return nil
            }
        }

        private func resolveForm(_ formID: FormID) -> ReferenceKey? {
            guard let resolver = game.scripts.bridge?.formIDResolver else { return nil }
            return ReferenceKey.resolve(formID, using: resolver)
        }

        /// The form a selector names by its object ID, such as a spell.
        func selectedForm(_ selector: Package.Target) -> ReferenceKey? {
            guard selector.kind == .objectID || selector.kind == .specificReference else {
                return nil
            }
            return resolveForm(FormID(selector.value))
        }

        /// Where a Shout aims: an actor's head, or for any other reference its position
        /// plus the centre of its base's `OBND` box, not turned or scaled
        /// (docs/skyrim/magic/shouts.md#the-target).
        public func shoutAimPoint(of target: ReferenceKey) -> SIMD3<Float>? {
            if let actor = game.actorWorld.combatActor(key: target) {
                return actor.feet + SIMD3(0, 0, actor.capsule.height * Self.headHeightShare)
            }
            guard let position = packageMoves.packageActorPosition(target) else { return nil }
            guard
                let keywords = game.aiRecords?.locationKeywords,
                let base = game.streamer.referenceEntry(key: target)?.placedReference?.base,
                let id = keywords.resolvedID(base, fromPlugin: FormIDResolver.loadOrderSpaceName),
                let bounds = keywords.bounds(of: id), !bounds.isEmpty
            else { return position }
            let centre = (SIMD3<Float>(bounds.minimum) + SIMD3<Float>(bounds.maximum)) * Self.half
            return position + centre
        }

        private static let half: Float = 0.5
        /// An actor's head point without a head node, as a share of its height.
        private static let headHeightShare: Float = 0.85

        /// The spell of the highest word of the shout a selector names.
        public func shoutSpell(for selector: Package.Target?) -> ReferenceKey? {
            selector.flatMap(selectedForm).flatMap(shoutSpell(of:))
        }

        /// The spell of the shout's highest word that has one; an NPC never checks which
        /// words it knows. Nil when the shouts are not loaded.
        public func shoutSpell(of key: ReferenceKey) -> ReferenceKey? {
            guard
                let shouts = game.aiRecords?.shoutStore,
                let shout = shouts.shouts.values
                    .first(where: { ReferenceKey(resolved: $0.id) == key })
            else { return nil }
            return AIPackageShoutAdapter.highestSpell(of: shout)
        }

        /// Resident references within `reach` of `point`, in key order.
        func residentPlaced(
            near point: SIMD3<Float>,
            within reach: Float
        ) -> [RuntimeReferenceEntry] {
            game.streamer.residentReferenceIndex().sortedEntries().filter { entry in
                AIPackageMovesAdapter.Places.placedPosition(entry)
                    .map { simd_distance($0, point) <= reach } ?? false
            }
        }
    }
}

extension AIPackageActsAdapter {
    func packageReference(
        _ target: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> ReferenceKey? {
        references.packageReference(target, actor: actor, aliasQuest: aliasQuest)
    }
}
