// The search a group shares: its points, its area, and the map of what its members saw.
// See docs/skyrim/combat/search.md.

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

extension CombatLoopRuntime {
    /// The part of a search that belongs to a whole group.
    struct SearchSteps {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
    }
}

extension CombatLoopRuntime.SearchSteps {
    private var step: Float {
        CombatLoopRuntime.fixedStepSeconds
    }

    /// One step of every group's search, before its members move.
    func advance() {
        for var group in owner.groups.ordered {
            group.searchPoints.advance(by: step)
            if group.isSearching {
                search(&group)
            } else if group.search != nil {
                group.search = nil
                group.searchPoints.clear()
            }
            owner.groups[group.id] = group
        }
        for key in owner.searchers.keys.sorted()
            where owner.groups.group(of: key)?.isSearching != true
        {
            breakOff(key)
            owner.searchers[key] = nil
        }
    }

    /// The blow counts for the group of `victim`, and is worth a look during its search.
    func noteHit(on victim: ReferenceKey, by attacker: ReferenceKey) {
        guard
            let group = owner.groups.group(of: victim), group.targets.contains(attacker),
            let place = feet(of: attacker)
        else { return }
        owner.groups[group.id]?.hits[attacker] = CombatGroupHit(
            place: place, time: owner.stepSeconds
        )
        if group.isSearching {
            owner.groups[group.id]?.searchPoints.add(.hit, at: place)
        }
    }

    /// Something else moves `key` now. One that is out of sight behind a door comes back.
    func breakOff(_ key: ReferenceKey) {
        guard let searcher = owner.searchers[key] else { return }
        if searcher.door?.goneSeconds != nil {
            world.combatSearch.comeBack(key)
        }
        owner.searchers[key]?.task = .stand(seconds: 0)
        owner.searchers[key]?.looksRound = false
    }

    private func feet(of key: ReferenceKey) -> SIMD3<Float>? {
        key == .player ? world.combatPlayer.feet : world.combatActor(key: key)?.feet
    }

    // MARK: - The group

    private func search(_ group: inout CombatGroup) {
        guard var search = group.search else {
            var search = CombatGroupSearch()
            addFirstPoints(to: &group, &search)
            renewArea(&search, of: group)
            group.search = search
            return
        }
        hear(&group, &search)
        search.untilArea -= step
        if search.untilArea <= 0 {
            renewArea(&search, of: group)
        }
        search.untilMark -= step
        if search.untilMark <= 0 {
            search.untilMark = CombatSearchMap.markSeconds
            mark(&search, for: group)
        }
        group.search = search
    }

    private func addFirstPoints(to group: inout CombatGroup, _ search: inout CombatGroupSearch) {
        let oldest = owner.stepSeconds - Double(CombatGroupSearch.hitAge)
        let hits = group.targets.compactMap { group.hits[$0] }.filter { $0.time > oldest }
        for hit in hits {
            group.searchPoints.add(.hit, at: hit.place)
        }
        for target in group.targets {
            let record = world.combatGroups.record(of: target, group: group.id)
            if
                hits.isEmpty, let place = record.lastKnown,
                record.lastKnownAge < CombatGroupSearch.knownAge
            {
                group.searchPoints.add(.lastKnown(wasSeen: record.wasSeen), at: place)
            }
            guard let heard = record.heard, heard.age < CombatGroupSearch.heardAge else { continue }
            group.searchPoints.add(.heard, at: heard.position)
            search.lastHeard = CombatSearchHeard(
                place: heard.position, time: owner.stepSeconds - Double(heard.age)
            )
        }
    }

    private func hear(_ group: inout CombatGroup, _ search: inout CombatGroupSearch) {
        for target in group.targets {
            guard
                let heard = world.combatGroups.record(of: target, group: group.id).heard,
                heard.age < CombatGroupSearch.heardAge
            else { continue }
            let time = owner.stepSeconds - Double(heard.age)
            guard search.isNew(heard.position, at: time) else { continue }
            group.searchPoints.add(.heard, at: heard.position)
            search.lastHeard = CombatSearchHeard(place: heard.position, time: time)
        }
    }

    private func renewArea(_ search: inout CombatGroupSearch, of group: CombatGroup) {
        search.untilArea = CombatSearchArea.updateSeconds
        let area = CombatSearchArea.area(
            of: group.searchPoints, old: search.area, members: weights(of: group),
            isIndoors: world.combatSearch.isIndoors
        )
        guard let area else { return }
        search.area = area
        guard var map = search.map else {
            search.map = CombatSearchMap(area: area, tiles: world.combatSearch.tiles(in: area))
            return
        }
        guard map.follows(area) else { return }
        map.move(to: area, tiles: world.combatSearch.tiles(in: area))
        search.map = map
    }

    private func weights(of group: CombatGroup) -> [CombatSearchWeight] {
        group.members.compactMap { member in
            guard
                let place = feet(of: member),
                let target = owner.targets[member].flatMap(feet(of:))
            else { return nil }
            return .member(at: place, targetDistance: simd_distance(place, target))
        }
    }

    /// Every member marks what it sees, the player too.
    private func mark(_ search: inout CombatGroupSearch, for group: CombatGroup) {
        guard var map = search.map else { return }
        for eye in group.members.compactMap(eye(of:)) {
            map.mark(world.combatSearch.seenTiles(of: map.tiles, by: eye))
        }
        let isFull = map.isFull
        if isFull {
            map.clearMarks()
        }
        search.map = map
        if isFull {
            renewArea(&search, of: group)
        }
    }

    private func eye(of key: ReferenceKey) -> NavigationSearchEye? {
        guard key != .player else {
            let player = world.combatPlayer
            return NavigationSearchEye(feet: player.feet, facing: player.facing)
        }
        return world.combatActor(key: key).flatMap {
            $0.isDead ? nil : NavigationSearchEye(feet: $0.feet, facing: $0.yaw)
        }
    }
}

extension CombatLoopRuntime {
    /// Every combat group with its search, in the order they were made.
    public var groupReadouts: [CombatGroupReadout] {
        groups.ordered.map { group in
            var readout = CombatGroupReadout(
                id: group.id, members: group.members, targets: group.targets
            )
            readout.search = group.search.map { searchReadout($0, of: group) }
            for member in group.members {
                readout.escapes[member] = escapes[member]?.taskName
            }
            return readout
        }
    }

    private func searchReadout(
        _ search: CombatGroupSearch, of group: CombatGroup
    ) -> CombatGroupReadout.Search {
        var readout = CombatGroupReadout.Search()
        readout.points = group.searchPoints.byUrgency.map {
            .init(place: $0.place, secondsLeft: $0.secondsLeft)
        }
        readout.centre = search.area?.centre
        readout.radius = search.area?.radius ?? 0
        readout.triangleCount = search.map?.tiles.count ?? 0
        readout.seenCount = search.map?.seen.count ?? 0
        readout.doors = search.takenDoors.sorted()
        for member in group.members {
            readout.tasks[member] = searchers[member]?.taskName
        }
        return readout
    }
}
