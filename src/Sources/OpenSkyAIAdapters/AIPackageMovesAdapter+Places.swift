// The places and targets a package names: locations, aliases, and patrol paths.

import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyNavigation
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

extension AIPackageMovesAdapter {
    public var places: Places {
        Places(owner: self, game: game)
    }

    public struct Places {
        let owner: AIPackageMovesAdapter
        let game: any AIPackageMovesHost

        public static func placedPosition(_ entry: RuntimeReferenceEntry) -> SIMD3<Float>? {
            entry.placedActor?.placement.position ?? entry.placedReference?.placement.position
        }

        /// Places OpenSky can name: a reference, a linked reference, a reference alias, and
        /// the actor itself. An empty reference alias falls back to the actor, as in the
        /// game.
        public func packagePlace(
            of location: Package.Location, actor: ReferenceKey, aliasQuest: FormID?
        ) -> PackagePlace? {
            let point: SIMD3<Float>? = switch location.kind {
            case .nearReference:
                location.formID
                    .flatMap { game.streamer.residentReferenceIndex().entry(for: $0) }
                    .flatMap(Self.placedPosition)
            case .nearLinkedReference:
                linkedReference(of: actor, keyword: location.value)
                    .flatMap(owner.packageActorPosition)
            case .inCell:
                location.formID.flatMap { cellPoint(of: $0, actor: actor) }
            case .referenceAlias:
                aliasQuest
                    .flatMap {
                        game.scripts.bridge?.questRuntime?.aliasResolution()
                            .reference(alias: location.value, in: $0)
                    }
                    .flatMap(owner.packageActorPosition)
                    ?? owner.packageActorPosition(actor)
            case .nearSelf:
                owner.packageActorPosition(actor)
            case .nearPackageStart:
                game.packages.packageStart(of: actor)?.position
                    ?? owner.packageActorPosition(actor)
            case .nearEditorLocation:
                game.streamer.referenceEntry(key: actor).flatMap(Self.placedPosition)
            default:
                nil
            }
            return point.map { PackagePlace(point: $0, radius: Self.radius(of: location)) }
        }

        /// The reference `actor` links to with the `KYWD` `keyword`; 0 is the link without
        /// one. Nil when the actor is not loaded or has no such link.
        func linkedReference(of actor: ReferenceKey, keyword: UInt32) -> ReferenceKey? {
            let entry = game.streamer.referenceEntry(key: actor)
            let links = entry?.placedReference?.linkedReferences
                ?? entry?.placedActor?.details.linkedReferences ?? []
            let wanted = FormID(keyword).nonNull
            guard
                let link = links.first(where: { $0.keyword == wanted }),
                let resolver = game.scripts.bridge?.formIDResolver
            else { return nil }
            return ReferenceKey.resolve(link.ref, using: resolver)?.namingPlayer
        }

        /// The cell's marker point. A walker outside an interior cell heads for it through
        /// load doors (docs/skyrim/ai/npc-door-travel.md).
        func cellPoint(of cell: FormID, actor: ReferenceKey) -> SIMD3<Float>? {
            let cache = owner.cellPoints
            guard let lookup = game.streamer.placedRecords else { return nil }
            let point: SIMD3<Float>?
            if let cached = cache.points[cell] {
                point = cached
            } else {
                point = game.aiRecords?.locationStore.flatMap { store in
                    InCellPoint.point(
                        of: cell, placements: store.persistentPlacements,
                        records: InCellPoint.Records(lookup: lookup)
                    )
                }
                cache.points[cell] = point
            }
            let elsewhere = lookup.location(ofCell: cell) == .interior(cell)
                && game.streamer.cellLocation(of: actor) != .interior(cell)
            cache.targets[actor] = elsewhere ? point.map { ($0, cell) } : nil
            return point
        }

        /// `fAIDistanceRadiusMinLocation`: the smallest radius of kinds 2 and 3.
        static let minimumLocationRadius: Int32 = 100

        /// Kind 1 ignores the `PLDT` radius; kinds 2 and 3 use at least 100.
        static func radius(of location: Package.Location) -> Int32 {
            switch location.kind {
            case .inCell: 0
            case .nearPackageStart, .nearEditorLocation:
                max(location.radius, minimumLocationRadius)
            default: location.radius
            }
        }

        /// Each running quest's alias packages, the higher-priority quest first.
        public func packageAliasStacks() -> [ReferenceKey: PackageAliasStack] {
            guard let quests = game.scripts.bridge?.questRuntime else { return [:] }
            var stacks: [ReferenceKey: PackageAliasStack] = [:]
            for quest in Self.aliasPackageQuests(quests.runningQuests()) {
                guard let table = attempt({ try quests.aliasState(of: quest.formID) })
                else { continue }
                for alias in quest.aliases where !alias.packages.isEmpty {
                    guard
                        let actor = table.reference(forAlias: alias.id),
                        stacks[actor] == nil
                    else {
                        continue
                    }
                    stacks[actor] = PackageAliasStack(packages: alias.packages, quest: quest.formID)
                }
            }
            return stacks
        }

        /// The running quests with alias packages, highest priority first. Only these
        /// are sorted; they are few.
        static func aliasPackageQuests(
            _ running: [(quest: Quest, key: ReferenceKey)]
        ) -> [Quest] {
            var result: [Quest] = []
            for entry in running
                where entry.quest.aliases.contains(where: { !$0.packages.isEmpty })
            {
                result.append(entry.quest)
            }
            result.sort { $0.priority > $1.priority }
            return result
        }

        public func packagePatrolPath(
            from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
        ) -> [SIMD3<Float>]? {
            let marker = start.kind == .linkedReference
                ? linkedReference(of: actor, keyword: start.value)
                : packageTargetKey(start, aliasQuest: aliasQuest)
            guard
                let key = marker,
                let lookup = game.streamer.placedRecords
            else { return nil }
            let path = lookup.linkedChain(from: key)
            return path.isEmpty ? nil : path
        }

        /// The reference a package's single-reference input names.
        public func packageTargetKey(
            _ target: Package.Target,
            aliasQuest: FormID?
        ) -> ReferenceKey? {
            switch target.kind {
            case .specificReference:
                game.scripts.bridge?.formIDResolver.flatMap {
                    ReferenceKey.resolve(FormID(target.value), using: $0)?.namingPlayer
                }
            case .referenceAlias:
                aliasQuest.flatMap {
                    game.scripts.bridge?.questRuntime?.aliasResolution()
                        .reference(alias: target.value, in: $0)
                }
            default:
                nil
            }
        }
    }
}

extension AIPackageMovesAdapter {
    func packagePlace(
        of location: Package.Location, actor: ReferenceKey, aliasQuest: FormID?
    ) -> PackagePlace? {
        places.packagePlace(of: location, actor: actor, aliasQuest: aliasQuest)
    }

    func packageAliasStacks() -> [ReferenceKey: PackageAliasStack] {
        places.packageAliasStacks()
    }

    func packagePatrolPath(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SIMD3<Float>]? {
        places.packagePatrolPath(from: start, actor: actor, aliasQuest: aliasQuest)
    }
}
