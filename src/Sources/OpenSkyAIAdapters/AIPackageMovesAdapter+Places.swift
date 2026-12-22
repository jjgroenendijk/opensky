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
public import OpenSkyWorldInterface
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
            let radius = Self.radius(of: location)
            if
                let key = placeReference(of: location, actor: actor, aliasQuest: aliasQuest),
                let point = owner.packageActorPosition(key)
                ?? persistentPoint(of: key, in: location, actor: actor)
            {
                return PackagePlace(
                    point: point, radius: radius,
                    reference: PackagePlaceReference(key: key, kind: referenceKind(key))
                )
            }
            let point: SIMD3<Float>? = switch location.kind {
            case .nearReference:
                location.formID
                    .flatMap { game.streamer.residentReferenceIndex().entry(for: $0) }
                    .flatMap(Self.placedPosition)
            case .inCell:
                location.formID.flatMap { cellPoint(of: $0, actor: actor) }
            case .referenceAlias, .nearSelf:
                owner.packageActorPosition(actor)
            case .nearPackageStart:
                game.packages.packageStart(of: actor)?.position
                    ?? owner.packageActorPosition(actor)
            case .nearEditorLocation:
                game.streamer.referenceEntry(key: actor).flatMap(Self.placedPosition)
            default:
                nil
            }
            return point.map {
                PackagePlace(
                    point: $0, radius: radius, space: pointSpace(of: location, actor: actor)
                )
            }
        }

        /// The cell or worldspace of a package's start or of the actor's editor location.
        private func pointSpace(
            of location: Package.Location, actor: ReferenceKey
        ) -> SceneSpace? {
            switch location.kind {
            case .nearPackageStart:
                game.packages.packageStart(of: actor)?.space
            case .nearEditorLocation:
                game.streamer.pluginPlacement(of: actor).flatMap {
                    SceneSpace(location: $0.home, worldspace: $0.worldspace)
                }
            default:
                nil
            }
        }

        private func persistentPoint(
            of key: ReferenceKey, in location: Package.Location, actor: ReferenceKey
        ) -> SIMD3<Float>? {
            guard
                location.kind == .nearLinkedReference,
                let plugin = game.streamer.pluginPlacement(of: key)
            else { return nil }
            return Self.persistentPoint(of: plugin, from: owner.packageActorSpace(actor))
        }

        /// A persistent reference stays in memory when its cell is not loaded, so a linked
        /// one in the actor's own space still gives a place.
        static func persistentPoint(
            of plugin: PluginPlacement, from actorSpace: SceneSpace?
        ) -> SIMD3<Float>? {
            guard
                plugin.entry.isPersistent,
                let space = SceneSpace(location: plugin.home, worldspace: plugin.worldspace),
                space == actorSpace
            else { return nil }
            return placedPosition(plugin.entry)
        }

        /// The reference a location is near, whose moves the place follows.
        private func placeReference(
            of location: Package.Location, actor: ReferenceKey, aliasQuest: FormID?
        ) -> ReferenceKey? {
            switch location.kind {
            case .nearReference:
                location.formID
                    .flatMap { game.streamer.residentReferenceIndex().entry(for: $0) }?.key
            case .nearLinkedReference:
                linkedReference(of: actor, keyword: location.value)
            case .referenceAlias:
                aliasQuest.flatMap {
                    game.scripts.bridge?.questRuntime?.aliasResolution()
                        .reference(alias: location.value, in: $0)
                }
            default:
                nil
            }
        }

        func referenceKind(_ key: ReferenceKey) -> PackagePlaceReference.Kind {
            guard key != .player else { return .actor }
            guard let entry = game.streamer.referenceEntry(key: key) else { return .other }
            guard let base = entry.placedReference?.base else { return .actor }
            if PackagePlaceReference.isPlainMarker(base: base) {
                return .marker
            }
            return game.streamer.placedRecords?.recordType(ofBase: base) == "FURN"
                ? .furniture : .other
        }

        /// The next reference of a sandbox centre's chain, from the records: a chain may
        /// leave the loaded cells. A link to nothing or to itself ends it.
        func nextPlace(after key: ReferenceKey) -> PackagePlaceStep? {
            let streamer = game.streamer
            guard
                let lookup = streamer.placedRecords,
                let entry = streamer.referenceEntry(key: key) ?? lookup.entry(for: key),
                let next = linkedReference(from: entry, keyword: 0), next != key,
                let point = owner.packageActorPosition(next)
                ?? lookup.entry(for: next).flatMap(Self.placedPosition)
            else { return nil }
            let reference = PackagePlaceReference(key: next, kind: referenceKind(next))
            return PackagePlaceStep(
                reference: reference, point: point,
                seconds: Self.details(of: entry)?.patrols.first?.idleTime
            )
        }

        private static func details(
            of entry: RuntimeReferenceEntry
        ) -> PlacedReferenceDetails? {
            entry.placedReference?.details ?? entry.placedActor?.details
        }

        /// The reference `actor` links to with the `KYWD` `keyword`; 0 is the link without
        /// one. Nil when the actor is not loaded or has no such link.
        func linkedReference(of actor: ReferenceKey, keyword: UInt32) -> ReferenceKey? {
            game.streamer.referenceEntry(key: actor)
                .flatMap { linkedReference(from: $0, keyword: keyword) }
        }

        private func linkedReference(
            from entry: RuntimeReferenceEntry, keyword: UInt32
        ) -> ReferenceKey? {
            let links = entry.placedReference?.linkedReferences
                ?? entry.placedActor?.details.linkedReferences ?? []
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
    func packageReferenceKind(_ reference: ReferenceKey) -> PackagePlaceReference.Kind {
        places.referenceKind(reference)
    }

    func packageNextPlace(after reference: ReferenceKey) -> PackagePlaceStep? {
        places.nextPlace(after: reference)
    }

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
