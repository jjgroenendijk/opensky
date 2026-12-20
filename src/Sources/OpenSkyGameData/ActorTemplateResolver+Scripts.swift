import Foundation
public import OpenSkyFormatsESM

nonisolated extension ActorTemplateResolver {
    /// `VMAD` scripts after template inheritance (docs/skyrim/formats/vmad.md). The chain is
    /// followed
    /// while `useScript` is set and the template is an `NPC_`. The last `NPC_` adds its own
    /// scripts; one in the middle adds none, and a leveled list ends the walk before it.
    public func resolveScripts(base: FormID) throws -> ActorSourcedField<[AttachedScript]> {
        guard let start = actors[base.rawValue] else {
            throw ActorResolveError.missingTarget(base, referencedBy: nil)
        }
        var last = start
        var visited: Set<UInt32> = [base.rawValue]
        while
            last.templateFlags.contains(.useScript), let next = last.template,
            let npc = actors[next.rawValue], visited.insert(next.rawValue).inserted
        {
            last = npc
        }
        let own = start.scriptData.scripts
        guard last.formID != start.formID else {
            return ActorSourcedField(value: own.adding(template: []), source: start.formID)
        }
        return ActorSourcedField(
            value: own.adding(template: last.scriptData.scripts), source: last.formID
        )
    }

    /// `INAM`, the death item, through `useTraits`: the Creation Kit shows it on the
    /// Traits tab (docs/skyrim/actors/actor-resolution.md).
    public func resolveDeathItem(base: FormID) throws -> ActorSourcedField<FormID?> {
        let (npcs, _) = try resolveChain(base: base)
        return resolveField(in: npcs, flag: .useTraits) {
            ActorSourcedField(value: $0.details.deathItem, source: $0.formID)
        }
    }

    /// The `CNTO` items an actor carries, through `useInventory`, the flag that also
    /// carries the default outfit (UESP `NPC_` template flags).
    public func resolveCarriedItems(base: FormID) throws -> ActorSourcedField<[ContainerEntry]> {
        let (npcs, _) = try resolveChain(base: base)
        return resolveField(in: npcs, flag: .useInventory) {
            ActorSourcedField(value: $0.details.inventory, source: $0.formID)
        }
    }
}
