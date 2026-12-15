// How damage moves a reference through the stages of its base form's `DEST` data. Pure:
// the natives and the hits store the result in the script state. Stage flags are from
// xEdit `wbDefinitionsTES5.pas` (`DSTD`). See docs/engine/papyrus-destruction.md.

import Foundation
import OpenSkyFormatsESM

nonisolated struct DestructionProgress: Equatable, Sendable {
    /// Damage taken since the last `ClearDestruction`.
    var damage: Float = 0
    /// The `DSTD` index of the stage reached, 0 while intact.
    var stage = 0
    var isDestroyed = false

    static let capDamage: UInt8 = 0x01
    static let disable: UInt8 = 0x02
    static let destroy: UInt8 = 0x04
    static let ignoreExternalDamage: UInt8 = 0x08

    /// The health share a stage is reached at.
    private static func threshold(_ stage: Destructible.Stage, health: Float) -> Float {
        health * Float(stage.healthPercent) / 100
    }

    /// How many stages, in record order, `damage` has reached.
    private static func reachedCount(damage: Float, data: Destructible) -> Int {
        let health = Float(data.health)
        var count = 0
        for stage in data.stages {
            guard health - damage <= threshold(stage, health: health) else { break }
            count += 1
        }
        return count
    }

    /// Adds `amount` of damage and returns the stages it passed, in record order. Forced
    /// damage, such as a script's, passes the Ignore External Damage flag; other damage
    /// does nothing in such a stage and stops before the next one. A base that declares
    /// no stage makes the reference not destructible, so no damage is stored.
    mutating func apply(
        damage amount: Float, to data: Destructible, forced: Bool = true
    ) -> [Destructible.Stage] {
        let health = Float(data.health)
        guard
            data.makesReferenceDestructible, amount > 0, amount.isFinite, health > 0, !isDestroyed,
            damage < health
        else {
            return []
        }
        let start = Self.reachedCount(damage: damage, data: data)
        if !forced, start > 0, data.stages[start - 1].flags & Self.ignoreExternalDamage != 0 {
            return []
        }
        var newDamage = damage + amount
        var passed: [Destructible.Stage] = []
        for stage in data.stages.dropFirst(start) {
            let threshold = Self.threshold(stage, health: health)
            guard health - newDamage <= threshold else { break }
            if !forced, stage.flags & Self.ignoreExternalDamage != 0 {
                newDamage = min(newDamage, max(damage, health - threshold - Self.holdMargin))
                break
            }
            passed.append(stage)
            if stage.flags & Self.capDamage != 0 {
                newDamage = min(newDamage, health - threshold)
                break
            }
        }
        damage = min(newDamage, health)
        guard let last = passed.last else { return [] }
        stage = Int(last.index)
        if passed.contains(where: { $0.flags & Self.destroy != 0 }) {
            isDestroyed = true
        }
        return passed
    }

    /// An actor's stages follow its Health, not the `DEST` health: a stage is reached when
    /// current over base Health, as a percent rounded up, is at or below the stage's. A cap
    /// damage stage holds Health at its percent of base Health, which this returns.
    mutating func reach(
        health: Float, baseHealth: Float, data: Destructible
    ) -> (passed: [Destructible.Stage], floor: Float?) {
        guard baseHealth > 0, health.isFinite, !isDestroyed else { return ([], nil) }
        let start = reachedActorStageCount(baseHealth: baseHealth, data: data)
        func floor(_ stage: Destructible.Stage) -> Float {
            baseHealth * Float(stage.healthPercent) / 100
        }
        if start > 0, data.stages[start - 1].flags & Self.capDamage != 0 {
            return ([], floor(data.stages[start - 1]))
        }
        let percent = (max(0, health) / baseHealth * 100).rounded(.up)
        var passed: [Destructible.Stage] = []
        var held: Float?
        for next in data.stages.dropFirst(start) {
            guard percent <= Float(next.healthPercent) else { break }
            passed.append(next)
            if next.flags & Self.capDamage != 0 {
                held = floor(next)
                break
            }
        }
        if let last = passed.last {
            stage = Int(last.index)
        }
        damage = baseHealth - max(health, held ?? 0)
        isDestroyed = held == nil && health <= 0
        return (passed, held)
    }

    /// How many stages, in record order, the actor has passed. Stage indices start at 0, so
    /// a stored stage of 0 is the first stage only when the stored Health reached it.
    private func reachedActorStageCount(baseHealth: Float, data: Destructible) -> Int {
        guard let index = data.stages.firstIndex(where: { Int($0.index) == stage }) else {
            return 0
        }
        guard stage == 0 else { return index + 1 }
        let percent = (max(0, baseHealth - damage) / baseHealth * 100).rounded(.up)
        return damage > 0 && percent <= Float(data.stages[index].healthPercent) ? index + 1 : 0
    }

    /// Health kept above a stage that external damage may not reach.
    private static let holdMargin: Float = 0.001

    /// `SetDestroyed(true)` jumps to the last stage; false makes the object whole again.
    static func destroyed(_ isDestroyed: Bool, data: Destructible?) -> DestructionProgress {
        guard isDestroyed else { return DestructionProgress() }
        let last = data?.stages.map { Int($0.index) }.max() ?? 0
        let health = Float(data?.health ?? 0)
        return DestructionProgress(damage: health, stage: last, isDestroyed: true)
    }
}
