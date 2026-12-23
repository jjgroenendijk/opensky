import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `AIPackageSituationsAdapter` reads from the session.
@MainActor
public protocol AIPackageSituationsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var packages: any PackagePort { get }
    var perception: any PerceptionPort { get }
}

/// What each package actor's surroundings hold: the dead, and those who fight.
struct AIPackageSituationsAdapter {
    let game: any AIPackageSituationsHost

    /// An actor whose combat override package runs is held out of the fight, so it
    /// still counts as fighting while it stays hostile.
    func packageSituations(of actors: [ReferenceKey]) -> [ReferenceKey: PackageSituation] {
        let loop = game.combat.loop
        let observations = game.actorWorld.combatActors().map { actor in
            let engaged = loop?.phase(of: actor.key)?.isEngaged == true
            let held = game.packages.runtime?.source(for: actor.key) == .situation(.combat)
                && game.combat.combatHostility(of: actor.key) == .hostile
            return PackageSituationObservation(
                key: actor.key, position: actor.feet, isDead: actor.isDead,
                isFighting: !actor.isDead && (engaged || held)
            )
        }
        return PackageSituationScan.situations(
            of: actors, observations: observations, reacts: reacts
        )
    }

    /// The package it runs lets it react, or already is its answer, and it notices the other.
    func reacts(
        _ actor: ReferenceKey, to other: ReferenceKey, as situation: PackageSituation
    ) -> Bool {
        guard let packages = game.packages.runtime else { return false }
        if packages.source(for: actor) != .situation(situation) {
            let flags = packages.currentPackage(for: actor)?.package.general.interruptFlags
            let flag = situation == .spectator
                ? Package.watchesFightsFlag : Package.greetsCorpsesFlag
            guard (flags ?? 0) & flag != 0 else { return false }
        }
        return game.perception.runtime?.notices(other, by: actor) ?? true
    }
}
