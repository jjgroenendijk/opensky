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
public import OpenSkyWorldState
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
                let entry = game.streamer.referenceEntry(key: actor)
                let links = entry?.placedReference?.linkedReferences
                    ?? entry?.placedActor?.details.linkedReferences ?? []
                let keyword = FormID(target.value).nonNull
                return links.first { $0.keyword == keyword }.flatMap { resolveForm($0.ref) }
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

        /// Resident references within `reach` of `point`, nearest first.
        public func residentPlaced(
            near point: SIMD3<Float>, within reach: Float
        ) -> [(entry: RuntimeReferenceEntry, distance: Float)] {
            residentPlacedUnsorted(near: point, within: reach).sorted { $0.distance < $1.distance }
        }

        /// Resident references within `reach` of `point`, in key order.
        func residentPlacedUnsorted(
            near point: SIMD3<Float>, within reach: Float
        ) -> [(entry: RuntimeReferenceEntry, distance: Float)] {
            let entries = game.streamer.residentReferenceIndex().sortedEntries()
            return entries.compactMap { entry in
                let position = entry.placedReference?.placement.position
                    ?? entry.placedActor?.placement.position
                return position.map { (entry: entry, distance: simd_distance($0, point)) }
            }
            .filter { $0.distance <= reach }
        }

        public func find(
            _ selector: Package.Target, around center: SIMD3<Float>, radius: Float
        ) -> [ReferenceKey] {
            let reach = radius > 0 ? radius : AIPackageActsAdapter.findReach
            let candidates = residentPlaced(near: center, within: reach).map(\.entry)
            switch selector.kind {
            case .specificReference:
                let wanted = game.scripts.bridge?.formIDResolver
                    .flatMap { ReferenceKey.resolve(FormID(selector.value), using: $0) }
                return candidates.map(\.key).filter { $0 == wanted }
            case .objectID:
                return candidates.filter {
                    ConditionFunctions.baseForm(of: $0) == FormID(selector.value)
                }.map(\.key)
            case .objectType:
                guard let type = PackageObjectType(rawValue: selector.value) else { return [] }
                let match = ObjectTypeMatch(game: game)
                return candidates.filter { match.matches($0, type) }.map(\.key)
            default:
                return []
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

extension AIPackageActsAdapter {
    /// Whether a reference is of a package's object type.
    struct ObjectTypeMatch {
        let game: any AIPackageActsHost

        func matches(_ entry: RuntimeReferenceEntry, _ type: PackageObjectType) -> Bool {
            let base = ConditionFunctions.baseForm(of: entry).rawValue
            let items = game.inventory.runtime?.inventory.baselines.items
            switch type {
            case .weapon:
                return items?.weapons[base] != nil
            case .food:
                return items?.ingestibles[base]?.flags.contains(.food) == true
            case .furniture, .bed, .chair:
                let seats = game.streamer.residentInteraction(reference: entry.formID)?
                    .seats ?? []
                let wanted: UInt16? = type == .bed ? NIFFurnitureMarker.sleepAnimation
                    : type == .chair ? NIFFurnitureMarker.sitAnimation : nil
                return seats.contains { wanted == nil || $0.animationType == wanted }
            }
        }
    }
}
