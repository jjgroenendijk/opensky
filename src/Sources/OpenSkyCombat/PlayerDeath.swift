// The player at zero health: an essential player kneels in bleedout, any other player
// dies, and `fPlayerDeathReloadTime` later the newest save loads. The order of the
// message and the load is OpenSky's reading (docs/skyrim/physics/bleedout.md#player-death).

public import OpenSkyCombatInterface
public import OpenSkyGameData

/// The texts of the player's death and of bleedout.
nonisolated public enum PlayerDeathText: String, GameSettingTextKey {
    case reloading = "sMiscPlayerDeadMessage"
    case loadOption = "sMiscPlayerDeadLoadOption"
    case menuOption = "sMiscPlayerDeadMenuOption"
    case bleedingOut = "sBleedingOutMessage"
    /// Follows an actor's name: "Lydia is badly wounded."
    case essentialDown = "sEssentialCharacterDown"

    public var fallback: String {
        switch self {
        case .reloading: "Reloading the most recent save game"
        case .loadOption: "Reload"
        case .menuOption: "Main Menu"
        case .bleedingOut: "You can't continue fighting."
        case .essentialDown: "is badly wounded."
        }
    }
}

nonisolated public struct PlayerDeath: Equatable, Sendable {
    public private(set) var phase = PlayerDeathPhase.alive
    public let settings: DeathSettings
    /// A death was tried while something held it.
    private var wasTried = false

    public init(settings: DeathSettings = .vanilla) {
        self.settings = settings
    }

    public var isDead: Bool {
        phase.isDead
    }

    public var isBleedingOut: Bool {
        if case .bleedingOut = phase {
            return true
        }
        return false
    }

    /// What a hit on the kneeling player keeps; 1 otherwise.
    public var incomingDamageMult: Float {
        isBleedingOut ? max(settings.playerBleedoutDamageMult, 0) : 1
    }

    /// A load put the player back in the world.
    public mutating func reset() {
        phase = .alive
        wasTried = false
    }

    /// A kill while the player's death is held.
    public mutating func noteTriedDeath() {
        wasTried = true
    }

    public mutating func advance(
        by delta: Float,
        health: PlayerHealthSample
    ) -> [PlayerDeathCommand] {
        let step = delta.isFinite ? max(delta, 0) : 0
        switch phase {
        case .alive:
            guard wasTried || health.points <= 0 else { return [] }
            wasTried = health.atZero == .held || wasTried && health.atZero == .deferred
            switch health.atZero {
            case .deferred, .held: return []
            case .spared: return [.spareHealth]
            case .bleedsOut:
                phase = .bleedingOut(health: health.points)
                return [.enterBleedout]
            case .dies:
                phase = .dead(seconds: 0)
                return [.die]
            }
        case let .bleedingOut(before):
            guard !health.isHeld, BleedoutTracker.stands(health.points, from: before) else {
                phase = .bleedingOut(
                    health: health.isHeld ? min(before, health.points) : health.points
                )
                return []
            }
            phase = .alive
            return [.leaveBleedout]
        case let .dead(seconds):
            let waited = seconds + step
            guard waited >= settings.playerReloadSeconds else {
                phase = .dead(seconds: waited)
                return []
            }
            phase = .reloading
            return [.reloadNewestSave]
        case .reloading:
            return []
        }
    }
}
