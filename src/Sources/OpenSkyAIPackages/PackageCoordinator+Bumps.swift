// The package side of a bump: a reacting actor is held out of its package and picks it
// again when the reaction ends (docs/skyrim/combat/bump-reactions.md).

import OpenSkyFormatsESM
public import OpenSkyWorldInterface

extension PackageCoordinator {
    /// Starts reactions for this frame's contacts and moves the running ones on. A
    /// reacting actor is suspended; the app speaks and moves for the returned commands.
    public func advanceBumps(_ contacts: [BumpContact], now: Double) -> [BumpCommand] {
        let started = bumps.note(contacts, now: now, settings: settings.bump)
        for case let .speak(actor) in started {
            suspend(actor)
        }
        let (moves, finished) = bumps.advance(now: now, settings: settings.bump)
        for actor in finished {
            resume(actor)
        }
        return started + moves
    }
}
