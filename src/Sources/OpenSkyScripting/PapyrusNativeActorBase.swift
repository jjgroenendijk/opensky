// The natives that answer or read an actor base. A leveled actor has a temporary base of its
// own (docs/skyrim/items/leveled-lists.md). Signatures follow the Creation Kit wiki pages for
// `Actor`, `ActorBase`, and `Form`.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.MenusNatives {
    /// The actor base a script holds.
    private enum HeldBase {
        case record(FormID)
        case temporary(LeveledActorBase)

        /// The record behind the fields that no template flag governs.
        var ownRecord: FormID {
            switch self {
            case let .record(form): form
            case let .temporary(leveled): leveled.placed
            }
        }
    }

    static func installActorBaseNatives(into registry: inout PapyrusNativeRegistry) {
        withReference("Actor", "GetActorBase", into: &registry) { _, world, _, key in
            baseHandle(of: key, in: world)
        }
        withReference("Actor", "GetLeveledActorBase", into: &registry) { _, world, _, key in
            guard let base = world.temporaryBase(of: key) else {
                return baseHandle(of: key, in: world)
            }
            return .returned(world.objectHandle(for: base).map { .object($0) } ?? .none)
        }
        withBase("ActorBase", "GetSex", into: &registry) { _, menus, base in
            let sex = switch base {
            case let .record(form): menus.sex(ofBase: form)
            case let .temporary(leveled): leveled.sex
            }
            return .returned(.integer(Int32(sex ?? -1)))
        }
        withBase("ActorBase", "GetRace", into: &registry) { world, menus, base in
            let race = switch base {
            case let .record(form): menus.race(ofBase: form)
            case let .temporary(leveled): leveled.race
            }
            return formResult(race, in: world)
        }
        // A template chain that goes through a leveled list clears the unique flag
        // (docs/skyrim/actors/actor-resolution.md).
        withBase("ActorBase", "IsUnique", into: &registry) { _, menus, base in
            guard case let .record(form) = base else { return .returned(.boolean(false)) }
            return .returned(.boolean(menus.recordFlags(ofBase: form)?.contains(.unique) == true))
        }
        withBase("ActorBase", "GetGiftFilter", into: &registry) { world, menus, base in
            formResult(menus.giftFilter(ofBase: base.ownRecord), in: world)
        }
        withBase("Form", "GetName", into: &registry) { _, menus, base in
            let name = switch base {
            case let .record(form): menus.name(of: form)
            case let .temporary(leveled): leveled.baseData.name
            }
            return .returned(.string(name ?? ""))
        }
        withReference("ObjectReference", "GetVoiceType", into: &registry) { _, world, menus, key in
            let base = key == .player ? FormID(0x7) : world.baseObject(of: key)
            return formResult(
                world.leveledBase(of: key)?.voiceType ?? base.flatMap(menus.voiceType(ofBase:)),
                in: world
            )
        }
    }

    private static func baseHandle(
        of key: ReferenceKey, in world: PapyrusWorldStateBridge
    ) -> PapyrusNativeResult {
        let base = key == .player
            ? world.referenceKey(forFormID: FormID(0x7)) : world.placedBase(of: key)
        return .returned(base.flatMap(world.objectHandle(for:)).map { .object($0) } ?? .none)
    }

    private static func formResult(
        _ form: FormID?, in world: PapyrusWorldStateBridge
    ) -> PapyrusNativeResult {
        .returned(form.map {
            PapyrusNativeFunctions.InventoryNatives.formHandle($0, in: world)
        } ?? .none)
    }

    private static func withBase(
        _ script: String, _ name: String,
        into registry: inout PapyrusNativeRegistry,
        body: @escaping @MainActor (
            PapyrusWorldStateBridge, any PapyrusMenuBridge, HeldBase
        ) -> PapyrusNativeResult
    ) {
        withReference(script, name, into: &registry) { call, world, menus, key in
            if let actor = world.worldState.actor(withTemporaryBase: key) {
                guard let leveled = world.leveledBase(of: actor) else {
                    return failure(call, "\(name) needs the records of a leveled actor")
                }
                return body(world, menus, .temporary(leveled))
            }
            guard let form = world.localFormID(of: key) else {
                return noObject(call, "\(name) needs the menu bridge and a form")
            }
            return body(world, menus, .record(form))
        }
    }
}

extension PapyrusWorldStateBridge {
    /// What the temporary base of `actor` holds. Nil for the player and for an actor with no
    /// leveled list in its template chain.
    func leveledBase(of actor: ReferenceKey) -> LeveledActorBase? {
        guard actor != .player, let placed = baseObject(of: actor) else { return nil }
        return menus?.leveledActorBase(of: actor, base: placed)
    }

    /// The temporary base of `actor`, or nil when it uses its placed record.
    func temporaryBase(of actor: ReferenceKey) -> ReferenceKey? {
        if let made = worldState.component(TemporaryActorBase.self, for: actor) {
            return made.base
        }
        guard leveledBase(of: actor) != nil else { return nil }
        return worldState.temporaryBase(of: actor, in: cellLocation(of: actor))
    }

    /// The base a reference was placed with: a record, or the temporary base a script passed.
    func placedBase(of key: ReferenceKey) -> ReferenceKey? {
        worldState.placedTemporaryBase(of: key)
            ?? baseObject(of: key).flatMap(referenceKey(forFormID:))
    }

    /// The deaths of the actors that scripts placed with the temporary base `base`. Nil when no
    /// actor has that base.
    func deadCount(ofTemporaryBase base: ReferenceKey) -> Int? {
        guard worldState.actor(withTemporaryBase: base) != nil else { return nil }
        return worldState.sortedDirtyKeys()
            .filter { worldState.placedTemporaryBase(of: $0) == base }
            .reduce(0) { count, key in
                let isDead = worldState.component(ActorDeathState.self, for: key)?.isDead == true
                let change = scriptedState(of: key).value(ScriptedStateName.deadCountChange) ?? 0
                return count + (isDead ? 1 : 0) + Int(change)
            }
    }

    /// A new temporary base is a copy of the one the actor was placed with. The "use base
    /// data" flags come from the picked record instead when the template says so.
    func copyScriptFlags(
        ofBase old: ReferenceKey, of actor: ReferenceKey, to new: ReferenceKey
    ) {
        guard let leveled = leveledBase(of: actor) else { return }
        let picked = [ScriptedStateName.essential, ScriptedStateName.protected]
        let names = [ScriptedStateName.invulnerable] + (leveled.baseData.isPicked ? [] : picked)
        let state = scriptedState(of: old)
        for name in names {
            guard let value = state.flag(name) else { continue }
            updateScriptedState(of: new) { $0.setFlag(name, value) }
        }
    }
}
