// Stealth points and the record of each target that hostile observers share. See
// docs/skyrim/ai/detection.md#keeping-a-combat-target.

public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd

/// The combat groups, by member and as checked pairs.
nonisolated struct PerceptionGroupIndex: Equatable {
    private var groupIDs: [ReferenceKey: Int] = [:]
    private var listed: Set<CombatRecordKey> = []
    /// Every member with every target of its group.
    private(set) var pairs: Set<DetectionPairKey> = []

    init(_ groups: [PerceptionGroup] = []) {
        for group in groups {
            for target in group.targets {
                listed.insert(CombatRecordKey(group: group.id, target: target))
            }
            for member in group.members {
                groupIDs[member] = group.id
                for target in group.targets where target != member {
                    pairs.insert(DetectionPairKey(observer: member, target: target))
                }
            }
        }
    }

    var records: Set<CombatRecordKey> {
        listed
    }

    var ids: Set<Int> {
        Set(groupIDs.values)
    }

    /// The record the pair adds to: that of the observer's group when the target is on its
    /// list, else the one the observers outside a group share.
    func record(of pair: DetectionPairKey) -> CombatRecordKey {
        let own = CombatRecordKey(group: groupIDs[pair.observer], target: pair.target)
        return listed.contains(own) ? own : CombatRecordKey(group: nil, target: pair.target)
    }
}

extension PerceptionRuntime {
    /// `target` struck `victim`: the pool of the victim's side waits
    /// `fCombatStealthPointRegenAttackedWaitTime` and holds at most 50 points, and that side
    /// has a place to search.
    public func noteAttack(by target: ReferenceKey, on victim: ReferenceKey) {
        let record = groups.record(of: DetectionPairKey(observer: victim, target: target))
        alert(
            record, wait: stealthPoints.attackedWait, cap: CombatTargetTrack.hitPointCap,
            place: targetIndex[target]?.feet
        )
    }

    /// A hit or a detection event of the target.
    func alert(_ record: CombatRecordKey, wait: Float, cap: Float, place: SIMD3<Float>?) {
        var pool = pool(of: record)
        pool.holdRefill(for: wait)
        pool.cap(at: cap)
        pools[record] = pool
        if let place {
            tracks[record, default: newTrack(of: record)].addSearchPlace(place)
        }
    }

    /// `observer` detects `target` outright, as the target of a caught pickpocket does.
    /// The value then stays for the time between two checks, and the shared record holds
    /// a hostile observer on the target while it stays noticed. The player as `observer`
    /// gets a stored record.
    public func reveal(_ target: ReferenceKey, to observer: ReferenceKey) {
        guard observer != .player else {
            recordPlayerDetects(target)
            return
        }
        let key = DetectionPairKey(observer: observer, target: target)
        let feet = targetIndex[target]?.feet
        pairs[key] = (pairs[key] ?? .unaware).revealed(at: feet)
        store(pairs[key], for: key)
        revealedUntil[key] = stepCount + Self.steps(in: Self.revealedSeconds)
        detectedPairs.insert(key)
        if let feet {
            let record = groups.record(of: key)
            tracks[record, default: newTrack(of: record)].notice(at: feet)
        }
    }

    public func clearSightPoint(
        of target: ReferenceKey, by observer: ReferenceKey
    ) -> ActorBodyPoint? {
        let record = groups.record(of: DetectionPairKey(observer: observer, target: target))
        guard tracks[record]?.phase == .noticed else { return nil }
        return state(observer: observer, target: target).sightPoint
    }

    // MARK: - The records of the groups

    /// What group `group` knows of `target`. A target it just listed has a new record.
    public func combatRecord(of target: ReferenceKey, group: Int) -> CombatTargetRecord {
        let key = CombatRecordKey(group: group, target: target)
        let track = tracks[key] ?? newTrack(of: key)
        var record = CombatTargetRecord()
        record.phase = track.phase
        record.value = bestValues[key]
        record.points = pool(of: key).points
        record.lostSeconds = track.lostSeconds
        record.lastKnown = track.lastKnown
        record.lastKnownAge = track.lastKnownAge
        record.heard = track.heard
        record.wasSeen = track.wasSeen
        return record
    }

    /// `receiver` takes in the records of `incoming`, which joins it.
    public func mergeCombatRecords(of incoming: Int, into receiver: Int) {
        for key in tracks.keys where key.group == incoming {
            let kept = CombatRecordKey(group: receiver, target: key.target)
            tracks[kept, default: .listed()].merge(tracks[key] ?? .listed())
            var points = pool(of: kept)
            points.cap(at: pool(of: key).points)
            pools[kept] = points
            bestValues[kept] = [bestValues[kept], bestValues[key]].compactMap(\.self).max()
        }
    }

    /// A group that splits off starts with what the old one knew.
    public func copyCombatRecords(of group: Int, to other: Int) {
        for key in tracks.keys where key.group == group {
            let copy = CombatRecordKey(group: other, target: key.target)
            tracks[copy] = tracks[key]
            pools[copy] = pools[key]
            bestValues[copy] = bestValues[key]
        }
    }

    func dropRecordsOfEndedGroups() {
        let live = groups.records
        let lives = { (key: CombatRecordKey) in key.group == nil || live.contains(key) }
        guard !tracks.keys.allSatisfy(lives) || !pools.keys.allSatisfy(lives) else { return }
        tracks = tracks.filter { lives($0.key) }
        pools = pools.filter { lives($0.key) }
        bestValues = bestValues.filter { lives($0.key) }
    }

    func newTrack(of key: CombatRecordKey) -> CombatTargetTrack {
        key.group == nil ? CombatTargetTrack() : .listed()
    }

    func pool(of key: CombatRecordKey) -> StealthPointPool {
        if let pool = pools[key] {
            return pool
        }
        var pool = StealthPointPool(settings: stealthPoints)
        if key.group != nil {
            pool.cap(at: CombatTargetRecord.firstPoints)
        }
        return pool
    }

    // MARK: - The step

    /// Drains or refills the points of each record from the best detection value of its
    /// observers, then reads those pairs through the points and the record.
    func updateStealthPoints(world _: any PerceptionWorld) {
        var watchers: [CombatRecordKey: [DetectionPairKey]] = [:]
        for key in groups.records {
            watchers[key] = []
        }
        for key in order {
            let record = groups.record(of: key)
            guard record.group != nil || observerIndex[key.observer]?.isAggressive == true else {
                detectedPairs.remove(key)
                continue
            }
            watchers[record, default: []].append(key)
        }
        for target in targets where tracks[CombatRecordKey(group: nil, target: target.key)] != nil {
            let shared = CombatRecordKey(group: nil, target: target.key)
            watchers[shared, default: []] += []
        }
        let distant = distantDetections()
        for (record, keys) in watchers {
            if let target = targetIndex[record.target] {
                advance(record, watchedBy: keys, target: target)
            } else if let place = distant[record] {
                advanceDistant(record, place: place)
            } else if tracks[record] != nil || record.group != nil {
                advanceUnloaded(record)
            }
        }
    }

    /// A target that is not loaded gives no member a result.
    private func advanceUnloaded(_ record: CombatRecordKey) {
        bestValues[record] = nil
        var track = tracks[record] ?? newTrack(of: record)
        track.advance(
            CombatTargetSighting(
                value: DetectionBreakdown.uncheckedValue, counts: false,
                position: SIMD3(repeating: .infinity)
            ),
            by: Self.fixedStepSeconds
        )
        tracks[record] = track
    }

    private func advance(
        _ record: CombatRecordKey, watchedBy keys: [DetectionPairKey], target: PerceptionTarget
    ) {
        let values = keys.compactMap { pairs[$0]?.breakdown.value }
        bestValues[record] = values.max()
        let highest = values.max() ?? 0
        let threshold = stealthPoints.threshold(isSneaking: target.isSneaking)
        let isOver = values.contains { $0 > threshold }
        var sighting = CombatTargetSighting(
            value: values.max(), counts: isOver || (highest > 0 && pool(of: record).points <= 0),
            position: target.feet
        )
        sighting.isInvisible = target.traits.isInvisible
        sighting.memberSeesTarget = keys.contains {
            pairs[$0]?.hasLineOfSight == true && pairs[$0]?.isInViewCone == true
        }
        let track = settle(record, sighting: sighting, highest: highest, isOver: isOver)
        for key in keys {
            apply(track, threshold: threshold, to: key)
        }
    }

    /// Advances the record of a target and its points by one step.
    @discardableResult
    func settle(
        _ record: CombatRecordKey, sighting: CombatTargetSighting, highest: Float, isOver: Bool
    ) -> CombatTargetTrack {
        var pool = pool(of: record)
        var track = tracks[record] ?? newTrack(of: record)
        let wasLost = track.phase == .lost
        track.advance(sighting, by: Self.fixedStepSeconds)
        if record.group == nil, track.lostSeconds >= CombatTargetTrack.forgetSeconds {
            track = CombatTargetTrack()
            pool = StealthPointPool(settings: stealthPoints)
        }
        if track.phase == .lost, !wasLost {
            pool.holdRefill(for: stealthPoints.refillWait)
        }
        pool.advance(
            highestValue: highest, overThreshold: isOver, by: Self.fixedStepSeconds,
            settings: stealthPoints, mayRefill: track.phase != .noticed
        )
        pools[record] = pool
        tracks[record] = track
        return track
    }

    /// One observer's state: detected over the threshold, or while the target is noticed
    /// and the observer perceives it or detected it before. A target seen while its points
    /// still last is suspicious.
    private func apply(_ track: CombatTargetTrack, threshold: Float, to key: DetectionPairKey) {
        guard var pair = pairs[key] else { return }
        let value = pair.breakdown.value
        let keeps = track.phase == .noticed && (value > 0 || detectedPairs.contains(key))
        if value > threshold || keeps {
            detectedPairs.insert(key)
            pair.state = .detected
        } else {
            detectedPairs.remove(key)
            pair.state = pair.isDetected ? .suspicious : pair.noticed
        }
        if track.isListed, let place = track.lastKnown ?? track.heard?.position {
            pair.lastKnownPosition = place
        }
        pairs[key] = pair
    }
}
