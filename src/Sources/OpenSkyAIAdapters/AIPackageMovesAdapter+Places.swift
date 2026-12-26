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

        /// Places OpenSky can name: a reference, a linked reference, an alias, and the actor
        /// itself. A reference in another cell counts when it is in memory. An empty alias
        /// falls back to the actor (docs/skyrim/formats/packages.md#pkcu-and-public-data).
        public func packagePlace(
            of location: Package.Location, actor: ReferenceKey, aliasQuest: FormID?
        ) -> PackagePlace? {
            let radius = Self.radius(of: location)
            if
                let key = placeReference(of: location, actor: actor, aliasQuest: aliasQuest),
                let standing = standing(of: key, for: actor)
            {
                return PackagePlace(
                    point: standing.point, radius: radius,
                    reference: placeReference(key),
                    space: standing.space
                )
            }
            let point: SIMD3<Float>? = switch location.kind {
            case .inCell:
                location.formID.flatMap { cellPoint(of: $0, actor: actor) }
            case .referenceAlias, .locationAlias, .nearSelf:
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

        /// The interior of a cell location, and the cell or worldspace of a package's start
        /// or of the actor's editor location.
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
            case .inCell:
                location.formID.flatMap { cell in
                    game.streamer.placedRecords?.location(ofCell: cell) == .interior(cell)
                        ? .interior(cell) : nil
                }
            default:
                nil
            }
        }

        /// Where `key` stands, when it is in memory: a loaded reference, or a persistent one
        /// of a cell that is not loaded, disabled or not. `space` is set only when that is
        /// another space than the actor's, and the actor's walk then goes through load doors.
        private func standing(
            of key: ReferenceKey, for actor: ReferenceKey
        ) -> (point: SIMD3<Float>, space: SceneSpace?)? {
            if key == .player || game.streamer.referenceEntry(key: key) != nil {
                return owner.packageActorPosition(key).map { ($0, nil) }
            }
            guard
                let plugin = game.streamer.pluginPlacement(of: key),
                let unloaded = Self.unloaded(plugin, now: game.scripts.bridge?.placement(of: key))
            else { return nil }
            return route(actor, to: unloaded)
        }

        /// Notes the space a walk of `actor` to `standing` ends in, when it is not its own.
        func route(
            _ actor: ReferenceKey, to standing: (point: SIMD3<Float>, space: SceneSpace)
        ) -> (point: SIMD3<Float>, space: SceneSpace?) {
            guard standing.space != owner.packageActorSpace(actor) else {
                owner.cellPoints.note(nil, at: standing.point, for: actor)
                return (standing.point, nil)
            }
            owner.cellPoints.note(
                targetSpace(of: standing.space), at: standing.point, for: actor
            )
            return (standing.point, standing.space)
        }

        /// Where a reference of a cell that is not loaded stands: `now` once the session moved
        /// it, else its record. Only a persistent one is in memory.
        static func unloaded(
            _ plugin: PluginPlacement, now: ReferencePlacement?
        ) -> (point: SIMD3<Float>, space: SceneSpace)? {
            guard
                plugin.entry.isPersistent,
                let point = now?.state.transform.position ?? placedPosition(plugin.entry),
                let space = SceneSpace(
                    location: now?.location ?? plugin.home,
                    worldspace: now == nil ? plugin.worldspace : now?.worldspace
                )
            else { return nil }
            return (point, space)
        }

        private func targetSpace(of space: SceneSpace) -> NavigationTargetSpace? {
            switch space {
            case let .interior(cell):
                .interior(cell)
            case let .worldspace(name):
                owner.worldspaces?.formID(ignoringCaseOf: name).map { .world($0) }
            }
        }

        /// The reference a location is near, whose moves the place follows.
        private func placeReference(
            of location: Package.Location, actor: ReferenceKey, aliasQuest: FormID?
        ) -> ReferenceKey? {
            switch location.kind {
            case .nearReference:
                location.formID.flatMap { game.scripts.bridge?.formIDResolver?.key(of: $0) }
            case .nearLinkedReference:
                linkedReference(of: actor, keyword: location.value)
            case .referenceAlias:
                aliasQuest.flatMap {
                    game.scripts.bridge?.questRuntime?.aliasResolution()
                        .reference(alias: location.value, in: $0)
                }
            case .locationAlias:
                aliasQuest.flatMap { locationMarker(alias: location.value, in: $0) }
            default:
                nil
            }
        }

        /// The world location marker (`LCTN` `MNAM`) of the location in a quest's alias.
        func locationMarker(alias: UInt32, in quest: FormID) -> ReferenceKey? {
            guard
                let id = game.scripts.bridge?.questRuntime?.aliasResolution()
                    .location(alias: alias, in: quest),
                let marker = game.aiRecords?.locationStore?.location(id)?.location.worldMarker
            else { return nil }
            return game.scripts.bridge?.formIDResolver?.key(of: marker)
        }

        /// A heading marker and an idle marker give the walk to them an end heading.
        private func placeReference(_ key: ReferenceKey) -> PackagePlaceReference {
            let entry = game.streamer.referenceEntry(key: key)
                ?? game.streamer.pluginPlacement(of: key)?.entry
            let heading = entry?.placedReference.flatMap { placed in
                placed.base == InCellPoint.headingMarker
                    || game.streamer.placedRecords?.recordType(ofBase: placed.base) == "IDLM"
                    ? placed.placement.rotation.z : nil
            }
            return PackagePlaceReference(
                key: key, kind: referenceKind(key), endHeading: heading
            )
        }

        func referenceKind(_ key: ReferenceKey) -> PackagePlaceReference.Kind {
            guard key != .player else { return .actor }
            guard
                let entry = game.streamer.referenceEntry(key: key)
                ?? game.streamer.pluginPlacement(of: key)?.entry
            else { return .other }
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
            return PackagePlaceStep(
                reference: placeReference(next), point: point,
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
            if let point {
                cache.note(elsewhere ? .interior(cell) : nil, at: point, for: actor)
            }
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
    }
}

extension AIPackageMovesAdapter.Places {
    /// Each running quest's alias packages, the higher-priority quest first.
    public func packageAliasStacks() -> [ReferenceKey: [PackageAliasStack]] {
        guard let quests = game.scripts.bridge?.questRuntime else { return [:] }
        var stacks: [ReferenceKey: [PackageAliasStack]] = [:]
        for quest in Self.aliasPackageQuests(quests.runningQuests()) {
            guard let table = attempt({ try quests.aliasState(of: quest.formID) })
            else { continue }
            for alias in quest.aliases where alias.givesPackages {
                guard let actor = table.reference(forAlias: alias.id) else { continue }
                stacks[actor, default: []].append(
                    PackageAliasStack(
                        packages: alias.packages, quest: quest.formID, alias: alias.id,
                        priority: quest.priority, overrides: alias.packageOverrides
                    )
                )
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
            where entry.quest.aliases.contains(where: \.givesPackages)
        {
            result.append(entry.quest)
        }
        result.sort { $0.priority > $1.priority }
        return result
    }

    public func packagePatrolPath(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SIMD3<Float>]? {
        guard
            let key = patrolStart(start, actor: actor, aliasQuest: aliasQuest),
            let lookup = game.streamer.placedRecords
        else { return nil }
        let path = lookup.linkedChain(from: key)
        return path.isEmpty ? nil : path
    }

    func packageSkyMarkers(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SkyMarker] {
        patrolStart(start, actor: actor, aliasQuest: aliasQuest)
            .flatMap { game.streamer.placedRecords?.linkedSkyMarkers(from: $0) } ?? []
    }

    func packagePatrolMarkers(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [PatrolMarker] {
        patrolStart(start, actor: actor, aliasQuest: aliasQuest)
            .flatMap { game.streamer.placedRecords?.linkedPatrolMarkers(from: $0) } ?? []
    }

    func hasEndHeading(_ reference: ReferenceKey) -> Bool {
        placeReference(reference).endHeading != nil
    }

    private func patrolStart(
        _ start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> ReferenceKey? {
        start.kind == .linkedReference
            ? linkedReference(of: actor, keyword: start.value)
            : packageTargetKey(start, aliasQuest: aliasQuest)
    }

    /// The reference a package's single-reference input names.
    public func packageTargetKey(
        _ target: Package.Target,
        aliasQuest: FormID?
    ) -> ReferenceKey? {
        switch target.kind {
        case .specificReference:
            game.scripts.bridge?.formIDResolver?.key(of: FormID(target.value))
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

    func packageAliasStacks() -> [ReferenceKey: [PackageAliasStack]] {
        places.packageAliasStacks()
    }

    func packagePatrolPath(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SIMD3<Float>]? {
        places.packagePatrolPath(from: start, actor: actor, aliasQuest: aliasQuest)
    }

    func packageSkyMarkers(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SkyMarker] {
        places.packageSkyMarkers(from: start, actor: actor, aliasQuest: aliasQuest)
    }
}

extension FormIDResolver {
    /// The key of the reference a package names; `PlayerRef` is the player.
    func key(of reference: FormID) -> ReferenceKey? {
        ReferenceKey.resolve(reference, using: self)?.namingPlayer
    }
}

nonisolated extension Quest.Alias {
    var packageOverrides: [PackageSituation: FormID] {
        [
            .spectator: spectatorOverride, .observeDeadBody: observeDeadBodyOverride,
            .guardWarn: guardWarnOverride, .combat: combatOverride
        ].compactMapValues(\.self)
    }

    var givesPackages: Bool {
        !packages.isEmpty || !packageOverrides.isEmpty
    }
}
