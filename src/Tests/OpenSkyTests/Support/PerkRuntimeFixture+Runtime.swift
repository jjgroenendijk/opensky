// The perk runtime, its tree index, and the actor values the perk suites
// spend. Needs Progression, Actors, and the whole-game condition registry.

@testable public import OpenSkyActors
import OpenSkyConditions
public import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable public import OpenSkyGameData
@testable public import OpenSkyProgression
public import OpenSkyProgressionInterface
import OpenSkyWorldConditions
@testable public import OpenSkyWorldState

extension PerkRuntimeFixture {
    /// Where each fixture perk sits in the fixture tree.
    public static func trees(index: RecordIndex) -> PerkTreeIndex {
        PerkTreeIndex(
            information: informationStore(index: index),
            perks: perkStore(index: index)
        )
    }

    /// A perk runtime over a fresh world-state store, plus the store so a suite
    /// can snapshot it.
    ///
    /// The store argument is optional rather than defaulted because a
    /// main-actor default value cannot be written in a nonisolated context.
    public static func runtime(
        store: WorldStateStore? = nil
    ) throws -> (PerkRuntime, WorldStateStore) {
        let worldState = store ?? WorldStateStore()
        let records = try index()
        var conditions = ConditionContext(functions: .standard)
        conditions.data = ConditionDataResolution(
            keywords: KeywordStore(index: records), sourcePlugin: pluginName
        )
        return (
            PerkRuntime(
                store: worldState,
                perks: perkStore(index: records),
                conditions: conditions
            ),
            worldState
        )
    }

    /// A swing's subjects, with the weapon the first damage rank asks for in hand.
    public static var armedPlayer: PerkEvaluationSubjects {
        PerkEvaluationSubjects(owner: .player).binding(.weapon, to: ConditionFormSubject(
            id: ResolvedFormID(plugin: pluginName, objectID: weapon)
        ))
    }

    /// An actor-value runtime whose subjects start at 100 of everything and
    /// regenerate nothing, matching `SpellbookFixture.values`.
    public static func values(store: WorldStateStore) -> ActorValueRuntime {
        ActorValueRuntime(
            store: store,
            baselines: ActorValueBaselineFixture.flat()
        )
    }
}
