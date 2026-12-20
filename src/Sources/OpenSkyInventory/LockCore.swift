// Lock rules with no state of their own: what a press on a locked target does, and
// what its prompt says. See docs/skyrim/world/locks.md.

public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What the activation gate does with one press.
nonisolated public enum LockGateDecision: Equatable, Sendable {
    /// Not locked: the activation goes through.
    case proceed
    /// Locked, and the player carries the key: unlock, then go through.
    case unlockWithKey(FormID)
    case refuse(ActivationRefusal)
}

nonisolated public enum LockCore {
    public static func decide(lock: ReferenceLockState?, carriesKey: Bool) -> LockGateDecision {
        guard let lock, lock.isLocked else { return .proceed }
        if carriesKey, let key = lock.key {
            return .unlockWithKey(key)
        }
        return .refuse(.locked(level: lock.level, key: lock.key))
    }

    /// `interaction` as the HUD shows it: "Unlock Chest (Novice)" while locked.
    public static func labelled(
        _ interaction: PlacedInteraction,
        lock: ReferenceLockState?,
        texts: LockTexts = .vanilla,
        noviceMaximum: UInt8 = 1
    ) -> PlacedInteraction {
        guard let lock, lock.isLocked else { return interaction }
        let band = lock.difficulty(noviceMaximum: noviceMaximum)
        return interaction.relabelled(
            texts.unlock, name: "\(interaction.name) (\(texts.name(of: band)))"
        )
    }

    /// The level a leveled lock shows (`XLOC` flag 0x04): the authored level plus the
    /// encounter level times the whole part of `fLeveledLockMult`, at most 99
    /// (docs/skyrim/world/locks.md#leveled-locks).
    public static func leveledLevel(
        authored: UInt8, encounterLevel: Int, levelMultiplier: Float = 1.5
    ) -> UInt8 {
        guard LockDifficulty(level: authored).isPickable, levelMultiplier.isFinite else {
            return authored
        }
        let step = Int(levelMultiplier.rounded(.towardZero))
        let raised = Int(authored) + max(0, encounterLevel) * step
        return UInt8(clamping: min(raised, leveledLevelMaximum))
    }

    public static let leveledLevelMaximum = 99

    /// Why a press the gate refused cannot become a picking session, or nil when
    /// the minigame opens.
    public static func refusalNotice(
        for band: LockDifficulty, lockpicks: Int32, pursued: Bool = false
    ) -> LockNotice? {
        if !band.isPickable {
            return .requiresKey
        }
        if pursued {
            return .pursued
        }
        return lockpicks > 0 ? nil : .outOfLockpicks
    }
}
