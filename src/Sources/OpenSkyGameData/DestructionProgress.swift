// How damage moves a reference through the stages of its base form's `DEST` data. Pure:
// the natives and the hits store the result in the script state. Stage flags are from
// xEdit `wbDefinitionsTES5.pas` (`DSTD`). See docs/skyrim/scripting/papyrus-destruction.md.

import Foundation
public import OpenSkyFormatsESM

nonisolated public struct DestructionProgress: Equatable, Sendable {
    /// Damage taken since the last `ClearDestruction`.
    public var damage: Float = 0
    /// The `DSTD` index of the stage reached, 0 while intact.
    public var stage = 0
    public var isDestroyed = false

    public init(damage: Float = 0, stage: Int = 0, isDestroyed: Bool = false) {
        self.damage = damage
        self.stage = stage
        self.isDestroyed = isDestroyed
    }

    public static let capDamage: UInt8 = 0x01
    public static let disable: UInt8 = 0x02
    public static let destroy: UInt8 = 0x04
    public static let ignoreExternalDamage: UInt8 = 0x08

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

    /// The stages that lie ahead, in record order, each with the damage left to it.
    public func stagesAhead(
        in data: Destructible
    ) -> [(stage: Destructible.Stage, damage: Float)] {
        let health = Float(data.health)
        guard !isDestroyed, damage < health else { return [] }
        return data.stages.dropFirst(Self.reachedCount(damage: damage, data: data)).map {
            ($0, health - damage - Self.threshold($0, health: health))
        }
    }

    /// What the stage reached deals to the object each second.
    public func selfDamagePerSecond(in data: Destructible) -> Float {
        let reached = Self.reachedCount(damage: damage, data: data)
        return reached > 0 ? Float(data.stages[reached - 1].selfDamagePerSecond) : 0
    }

    /// Adds `amount` of damage and returns the stages it passed, in record order. Forced
    /// damage, such as a script's, passes the Ignore External Damage flag; other damage
    /// does nothing in such a stage and stops before the next one. A base that declares
    /// no stage makes the reference not destructible, so no damage is stored.
    public mutating func apply(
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

    /// An actor's stages follow its Health, not the `DEST` health or the hit's amount. The
    /// old percent comes from the value stored by the last check, the new one from current
    /// Health, both over whole base Health and rounded up; a stage is reached when new <=
    /// stage < old. A cap damage stage stores its own percent and stops; it never holds
    /// Health. See docs/skyrim/scripting/papyrus-destruction.md.
    public mutating func reach(
        health: Float, baseHealth: Float, data: Destructible, forced: Bool = false
    ) -> [Destructible.Stage] {
        let base = baseHealth.rounded(.down)
        guard base > 0, health.isFinite, !isDestroyed else { return [] }
        let current = max(0, health)
        let old = Self.actorPercent(base - damage, base: base)
        let new = Self.actorPercent(current, base: base)
        var stored = current
        var passed: [Destructible.Stage] = []
        for next in data.stages {
            let percent = Float(next.healthPercent)
            guard percent < old else { continue }
            guard new <= percent else { break }
            if !forced, next.flags & Self.ignoreExternalDamage != 0 {
                stored = max(current, base * percent / 100)
                break
            }
            passed.append(next)
            if next.flags & Self.capDamage != 0 {
                stored = base * percent / 100
                break
            }
        }
        damage = base - stored
        guard let last = passed.last else { return [] }
        stage = Int(last.index)
        if passed.contains(where: { $0.flags & Self.destroy != 0 }) {
            isDestroyed = true
        }
        return passed
    }

    /// A Health value as a percent of base, rounded up; above 0 Health it is at least 1.
    private static func actorPercent(_ value: Float, base: Float) -> Float {
        let percent = (max(0, value) / base * 100).rounded(.up)
        return value > 0 ? max(percent, 1) : percent
    }

    /// Health kept above a stage that external damage may not reach.
    private static let holdMargin: Float = 0.001

    /// `SetDestroyed(true)` jumps to the last stage; false makes the object whole again.
    public static func destroyed(_ isDestroyed: Bool, data: Destructible?) -> DestructionProgress {
        guard isDestroyed else { return DestructionProgress() }
        let last = data?.stages.map { Int($0.index) }.max() ?? 0
        let health = Float(data?.health ?? 0)
        return DestructionProgress(damage: health, stage: last, isDestroyed: true)
    }
}
