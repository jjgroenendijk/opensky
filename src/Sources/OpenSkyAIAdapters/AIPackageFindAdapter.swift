// The search of a Find procedure (docs/skyrim/ai/find-procedure.md).

import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AIPackageFindAdapter` reads from the session.
@MainActor
public protocol AIPackageFindHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var crime: any CrimePort { get }
    var furniture: any FurniturePort { get }
    var inventory: any InventoryPort { get }
    var packages: any PackagePort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

struct AIPackageFindAdapter {
    let game: any AIPackageFindHost
    let references: AIPackageActsAdapter.References

    /// What matches `selector`, sorted by its place and then nearest to the actor first.
    func find(
        _ selector: Package.Target, for actor: ReferenceKey,
        around center: SIMD3<Float>, radius: Float, searchesOwnInventory: Bool = true
    ) -> [PackageFind] {
        if selector.kind != .objectID, selector.kind != .objectType {
            // It names one reference, which counts at any distance.
            let quest = game.packages.runtime?.holdingQuest(for: actor)
            return references.packageReference(selector, actor: actor, aliasQuest: quest)
                .map { [find(of: $0, for: actor)] } ?? []
        }
        let feet = references.packageMoves.packageActorPosition(actor) ?? center
        let area = Area(center: center, radius: radius, feet: feet)
        var candidates = present(in: area) {
            $0.key != actor && matches($0, selector) && !isSkipped($0, for: actor)
        }.map { entry, distance in
            Candidate(
                find: PackageFind(reference: entry.key, place: place(of: entry.key, for: actor)),
                distance: distance
            )
        }
        if selector.kind == .objectID || PackageObjectType.isCarried(selector.value) {
            candidates += held(selector, for: actor, in: area)
        }
        if searchesOwnInventory {
            candidates += contents(of: actor, matching: selector)
                .map { content in
                    Candidate(
                        find: PackageFind(
                            reference: actor, item: content.item, count: content.count,
                            place: .ownInventory
                        ),
                        distance: 0
                    )
                }
        }
        return candidates
            .sorted { ($0.find.place.rank, $0.distance) < ($1.find.place.rank, $1.distance) }
            .map(\.find)
    }

    /// A named reference as an entry of an object list.
    func find(of reference: ReferenceKey, for actor: ReferenceKey) -> PackageFind {
        PackageFind(reference: reference, place: place(of: reference, for: actor))
    }

    private struct Candidate {
        let find: PackageFind
        let distance: Float
    }

    /// Where a Find looks, and where its actor stands.
    private struct Area {
        let center: SIMD3<Float>
        let radius: Float
        let feet: SIMD3<Float>
    }

    /// All of one form that a holder has.
    private struct Content {
        let item: FormID
        let count: Int
        let isWorn: Bool
    }

    private func place(of thing: ReferenceKey, for actor: ReferenceKey) -> PackageFind.Place {
        isForbidden(thing, for: actor) ? .owned : .free
    }

    private func isForbidden(_ thing: ReferenceKey, for actor: ReferenceKey) -> Bool {
        game.crime.crimeOwner(of: thing).map { owner in
            game.crime.crimeActor(actor).verdict(on: owner).isTheft
        } ?? false
    }

    /// The loaded references in `area` that `fits`, each with its distance from the actor. One
    /// that is disabled or deleted is not there, and a moved one lies at its new place.
    private func present(
        in area: Area, where fits: (RuntimeReferenceEntry) -> Bool
    ) -> [(entry: RuntimeReferenceEntry, distance: Float)] {
        game.streamer.residentReferenceIndex().sortedEntries().compactMap { entry in
            guard fits(entry) else { return nil }
            let state = ReferenceState(baseline: entry)
                .applying(game.worldState.delta(for: entry.key))
            guard state.enableState.isEnabled, !state.deletion.isDeleted else { return nil }
            let live = entry.placedActor == nil
                ? nil : references.packageMoves.packageActorPosition(entry.key)
            let point = live ?? state.transform.position
            guard simd_distance(point, area.center) <= area.radius else { return nil }
            return (entry, simd_distance(point, area.feet))
        }
    }

    /// What a Find passes over, although it matches.
    private func isSkipped(_ entry: RuntimeReferenceEntry, for actor: ReferenceKey) -> Bool {
        let base = ConditionFunctions.baseForm(of: entry)
        switch recordType(of: entry) {
        case "FURN":
            let seats = game.streamer.residentInteraction(reference: entry.formID)?.seats ?? []
            return isForbidden(entry.key, for: actor)
                || game.furniture.isFull(entry.key, seats: seats)
        case "BOOK":
            let books = game.inventory.runtime?.inventory.baselines.items.books
            return books?[base.rawValue]?.flags.contains(.cannotBeTaken) == true
        case "LIGH":
            return game.streamer.placedRecords?.isCarriedLight(base) != true
        default:
            return false
        }
    }

    private func matches(_ entry: RuntimeReferenceEntry, _ selector: Package.Target) -> Bool {
        let base = ConditionFunctions.baseForm(of: entry)
        guard selector.kind == .objectType else { return base == FormID(selector.value) }
        let items = game.inventory.runtime?.inventory.baselines.items
        var facts = PackageObjectFacts(item: base, items: items, recordType: recordType(of: entry))
        facts.isActor = entry.placedActor != nil
        let interaction = game.streamer.residentInteraction(reference: entry.formID)
        facts.givesProduce = interaction?.produce != nil
        facts.seatAnimations = Set(interaction?.seats.map(\.animationType) ?? [])
        return PackageObjectType.matches(selector.value, facts)
    }

    private func recordType(of entry: RuntimeReferenceEntry) -> FourCC? {
        entry.placedReference
            .flatMap { game.streamer.placedRecords?.recordType(ofBase: $0.base) }
    }
}

// MARK: - Containers and actors

extension AIPackageFindAdapter {
    /// The matching items in containers and on other actors. The distance is the holder's.
    private func held(
        _ selector: Package.Target, for actor: ReferenceKey, in area: Area
    ) -> [Candidate] {
        present(in: area) { entry in
            entry.key != actor && entry.key != .player
                && (entry.placedActor != nil || recordType(of: entry) == "CONT")
        }.flatMap { entry, distance in
            contents(of: entry.key, matching: selector).map { content in
                let find = PackageFind(
                    reference: entry.key, item: content.item, count: content.count,
                    place: place(inside: entry, isWorn: content.isWorn, for: actor)
                )
                return Candidate(find: find, distance: distance)
            }
        }
    }

    /// Only the owner faction of a container counts, so one that a person owns is open.
    private func place(
        inside holder: RuntimeReferenceEntry, isWorn: Bool, for actor: ReferenceKey
    ) -> PackageFind.Place {
        guard holder.placedActor == nil else {
            let isDead = game.actorWorld.combatActor(key: holder.key)?.isDead == true
            return isDead ? .openHolder : isWorn ? .worn : .carried
        }
        guard case .faction? = game.crime.crimeOwner(of: holder.key) else { return .openHolder }
        return isForbidden(holder.key, for: actor) ? .closedContainer : .openHolder
    }

    /// One entry for each matching form. A container has contents of its own once something used
    /// it, or from its load on when its base lists a levelled item. Any other gives nothing.
    private func contents(
        of holder: ReferenceKey, matching selector: Package.Target
    ) -> [Content] {
        guard
            let inventory = game.inventory.runtime?.inventory,
            let owner = game.streamer.inventoryHolder(of: holder)
        else { return [] }
        if case let .container(base) = owner.owner, !inventory.hasRuntimeInventory(owner) {
            let entries = inventory.baselines.items.container(base)?.entries ?? []
            guard entries.contains(where: { inventory.baselines.isLeveled($0.item) }) else {
                return []
            }
        }
        let state = inventory.inventory(of: owner)
        let items = inventory.baselines.items
        var counts: [FormID: Int] = [:]
        for stack in state.stacks where matches(stack.item, items: items, selector) {
            counts[stack.item, default: 0] += Int(stack.count)
        }
        return counts.sorted { $0.key.rawValue < $1.key.rawValue }
            .map { item, count in
                Content(item: item, count: count, isWorn: state.equipped.contains(item))
            }
    }

    private func matches(
        _ item: FormID, items: ItemDefinitionStore, _ selector: Package.Target
    ) -> Bool {
        guard selector.kind == .objectType else { return item == FormID(selector.value) }
        return PackageObjectType.matches(selector.value, PackageObjectFacts(
            item: item, items: items,
            recordType: game.streamer.placedRecords?.recordType(ofBase: item)
        ))
    }
}

extension PackageObjectFacts {
    /// What the record of an item or an object says.
    init(item: FormID, items: ItemDefinitionStore?, recordType: FourCC?) {
        self.init()
        self.recordType = recordType
        isFood = items?.ingestibles[item.rawValue]?.flags.contains(.food) == true
            || items?.ingredients[item.rawValue]?.flags.contains(.food) == true
        weapon = items?.weapons[item.rawValue]?.animationType
    }
}
