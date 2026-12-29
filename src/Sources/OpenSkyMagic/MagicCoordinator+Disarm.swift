// The Disarm effect in the session (docs/skyrim/magic/world-effects.md#disarm).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface

extension MagicCoordinator {
    struct Disarms {
        let coordinator: MagicCoordinator

        /// Staggers the target; its weapon falls once it is in its stagger.
        func begin(_ action: MagicWorldAction) {
            guard
                coordinator.world.disarmTarget(action.target.key)?
                    .canBeDisarmed(byShout: isShout(action.source)) == true
            else { return }
            coordinator.disarmWaits.begin(on: action.target, by: action.caster)
            coordinator.pendingCommands.append(
                .stagger(action.target.key, magnitude: DisarmWaits.staggerSize)
            )
        }

        func advance(delta: Float) {
            let world = coordinator.world
            let due = coordinator.disarmWaits.advance(seconds: delta) {
                world.disarmTarget($0)?.isStaggered == true
            }
            for wait in due where world.dropRightHandWeapon(of: wait.target.key) {
                empty(wait.target)
                if wait.caster == .player {
                    coordinator.incrementStat("Weapons Disarmed")
                }
            }
        }

        /// What the left hand holds goes back into the inventory.
        private func empty(_ target: ActorValueHolder) {
            coordinator.world.equipment?
                .emptyHands(.bothHands, on: InventoryHolder(actor: target))
            guard case .player = target.subject else { return }
            coordinator.pendingCommands
                .append(.notice(coordinator.texts.castNotices[.playerDisarmed]))
        }

        private func isShout(_ source: ReferenceKey?) -> Bool {
            source.flatMap { coordinator.caster?.spellbook.record($0)?.spellType } == .voice
        }
    }

    var disarms: Disarms {
        Disarms(coordinator: self)
    }
}
