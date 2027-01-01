// Which object each condition tab of a perk entry point runs on.
// See docs/skyrim/progression/perks.md#condition-tabs-and-their-subjects.

import OpenSkyFormatsESM
@testable import OpenSkyProgressionInterface
import Testing

struct PerkConditionSubjectTests {
    /// `DLC2TameDragonActivatePerk` asks on tab 1 for the keyword of a tamed dragon.
    @Test func theSecondTabOfAllowMountActorRunsOnTheMount() {
        #expect(PerkEntryPoint.allowMountActor.conditionSubject(atTab: 0) == .perkOwner)
        #expect(PerkEntryPoint.allowMountActor.conditionSubject(atTab: 1) == .target)
        #expect(PerkEntryPoint.allowMountActor.conditionSubject(atTab: 2) == nil)
    }

    /// An entry point without a row fails every tab after the first.
    @Test func everyEntryPointTheEngineReadsNamesItsSubjects() {
        let missing = PerkEntryPoint.engineRead.map(\.rawValue).filter {
            PerkConditionSubject.table[$0] == nil
        }
        #expect(missing.isEmpty)
    }
}
