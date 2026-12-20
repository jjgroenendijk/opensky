// PACK fragments: a package runs its begin fragment when its procedure starts, its end
// fragment when the procedure is done, and its change fragment when the actor leaves it.
// Each takes `akActor`, the actor running it
// (<https://ck.uesp.net/wiki/Package_Fragments>). Layout: docs/skyrim/formats/vmad.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusWorldRuntime.FragmentRuns {
    /// Instantiates the package's fragment script if needed and enqueues the fragment
    /// with flag `slot`. Keyed by the PACK's `ReferenceKey` plus the script name.
    @discardableResult
    public func queuePackageFragment(
        of package: Package,
        slot: UInt32,
        actor: ReferenceKey,
        formIDResolver: FormIDResolver
    ) -> Bool {
        guard
            let section = package.scriptData.recordFragments,
            let fragment = section.fragments.first(where: { $0.slot == slot }),
            !fragment.scriptName.isEmpty,
            let key = ReferenceKey.resolve(package.formID, using: formIDResolver)
        else { return false }
        let target = PapyrusInstanceKey(reference: key, scriptName: fragment.scriptName)
        if
            world.instancesByKey[target] == nil,
            world.lifecycle.scriptsLoading([fragment.scriptName])
        {
            world.lifecycle.deferUntilScriptsLoad { [weak world] in
                world?.fragmentRuns.queuePackageFragment(
                    of: package, slot: slot, actor: actor, formIDResolver: formIDResolver
                )
            }
            return false
        }
        guard
            attachRecordScript(
                target, declared: package.scriptData.scripts, formIDResolver: formIDResolver
            )
        else { return false }
        if
            let quest = package.details.ownerQuest
                .flatMap({ ReferenceKey.resolve($0, using: formIDResolver) })
        {
            world.fragmentQuests[key] = quest
        }
        world.enqueue(PapyrusScriptEvent(
            target: target,
            functionName: fragment.functionName,
            arguments: [.object(world.objectHandle(for: actor))]
        ))
        return true
    }
}

@MainActor
extension PapyrusWorldStateBridge.StoryEvents {
    @discardableResult
    public func runPackageFragment(
        of package: Package, slot: UInt32, actor: ReferenceKey
    ) -> Bool {
        guard
            let world = bridge.world,
            let formIDResolver = bridge.formIDResolver else { return false }
        return world.fragmentRuns.queuePackageFragment(
            of: package, slot: slot, actor: actor, formIDResolver: formIDResolver
        )
    }

    /// The actor event that goes with a package fragment slot: start, end, or change.
    @discardableResult
    public func queuePackageEvent(slot: UInt32, package: FormID, actor: ReferenceKey) -> Int {
        let name: String
        switch slot {
        case 0x01: name = PapyrusEngineEvents.onPackageStart
        case 0x02: name = PapyrusEngineEvents.onPackageEnd
        case 0x04: name = PapyrusEngineEvents.onPackageChange
        default: return 0
        }
        return bridge.world?.scriptEvents
            .queuePackageEvent(name, package: package, actor: actor) ?? 0
    }
}
