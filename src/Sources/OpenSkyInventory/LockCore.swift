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
    /// Locked, and the player carries the key: unlock, then start the press again.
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

    /// `interaction` as the HUD shows it while locked: "Unlock", its name, and the level.
    /// `keepsVerb` leaves the red verb of a container whose content is not the player's.
    public static func labelled(
        _ interaction: PlacedInteraction,
        lock: ReferenceLockState?,
        texts: LockTexts = .vanilla,
        noviceMaximum: UInt8 = 1,
        keepsVerb: Bool = false
    ) -> PlacedInteraction {
        guard let lock, lock.isLocked else { return interaction }
        let band = lock.difficulty(noviceMaximum: noviceMaximum)
        var labelled = keepsVerb ? interaction : interaction.relabelled(texts.unlock)
        labelled.promptDetail = texts.name(of: band)
        return labelled
    }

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
