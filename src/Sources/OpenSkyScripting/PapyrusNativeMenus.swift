// The race menu, map marker, fast travel, HUD cart mode, identity, and MoveTo natives.
// The menus answer through `PapyrusMenuBridge`, which the app sets. Signatures follow
// the Creation Kit wiki pages for `Game`, `ObjectReference`, `Actor`, `ActorBase`, and `Form`.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusMenuBridge {
    public func leveledBase(of _: ReferenceKey, base: FormID) -> FormID? {
        base
    }

    public func recordShouts(ofBase _: FormID) -> [ReferenceKey] {
        []
    }
}

extension PapyrusNativeFunctions.MenusNatives {
    public static func installMenus(into registry: inout PapyrusNativeRegistry) {
        game("ShowRaceMenu", into: &registry) { _, menus in
            menus.showRaceMenu(limited: false)
            return .returned(.none)
        }
        game("ShowLimitedRaceMenu", into: &registry) { _, menus in
            menus.showRaceMenu(limited: true)
            return .returned(.none)
        }
        game("EnableFastTravel", into: &registry) { call, menus in
            menus.setFastTravelEnabled(boolean(call, at: 0, default: true))
            return .returned(.none)
        }
        game("IsFastTravelControlsEnabled", into: &registry) { _, menus in
            .returned(.boolean(menus.isFastTravelEnabled))
        }
        game("SetHudCartMode", into: &registry) { call, menus in
            menus.setHUDCartMode(boolean(call, at: 0, default: true))
            return .returned(.none)
        }
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: "FastTravel"
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge, let menus = world.menus,
                let handle = objectArgument(call, at: 0),
                let marker = world.referenceKey(for: handle)
            else { return failure(call, "FastTravel needs a world and a destination") }
            _ = menus.fastTravel(to: marker)
            return .returned(.none)
        })
        installMarkerNatives(into: &registry)
        installIdentityNatives(into: &registry)
        installMoveTo(into: &registry)
        installOpenInventory(into: &registry)
        installMenuScreens(into: &registry)
    }

    /// `Game.ShowTrainingMenu(akTrainer)` and `Actor.ShowGiftMenu(abGivingGift, ...)`.
    private static func installMenuScreens(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: "ShowTrainingMenu"
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge, let menus = world.menus,
                let handle = objectArgument(call, at: 0),
                let trainer = world.referenceKey(for: handle)
            else { return failure(call, "ShowTrainingMenu needs a world and a trainer") }
            menus.showTrainingMenu(trainer: trainer)
            return .returned(.none)
        })
        // OpenSky returns at once with 0 favor points: the favor rule has no source yet.
        withReference("Actor", "ShowGiftMenu", into: &registry) { call, world, menus, key in
            let filter = objectArgument(call, at: 1).flatMap(world.referenceKey(for:))
                .flatMap(world.formListEntries(of:))
            menus.showGiftMenu(
                actor: key, giving: boolean(call, at: 0, default: true),
                filter: filter,
                showsStolenItems: boolean(call, at: 2, default: false)
            )
            return .returned(.integer(0))
        }
    }

    /// `MoveTo(akTarget, afX, afY, afZ, abMatchRotation)`. The opening quest moves the
    /// player through an `Actor`-typed variable, so both names are registered. A reference
    /// may be unloaded and may change cells (docs/skyrim/scripting/papyrus-moveto.md).
    private static func installMoveTo(into registry: inout PapyrusNativeRegistry) {
        for script in ["ObjectReference", "Actor"] {
            withReference(script, "MoveTo", into: &registry) { call, world, menus, key in
                guard
                    let handle = objectArgument(call, at: 0),
                    let target = world.referenceKey(for: handle)
                else {
                    return failure(call, "MoveTo needs a target reference")
                }
                let offsets = (1 ... 3).map { float(call, at: $0) ?? 0 }
                guard offsets.allSatisfy(\.isFinite) else {
                    return failure(call, "MoveTo needs finite offsets")
                }
                guard key != .player else {
                    guard !world.actorValues.isDead(key) else {
                        return failure(call, "MoveTo cannot move a dead player")
                    }
                    _ = world.natives.player.dismount?(key)
                    menus.movePlayer(
                        to: target, offset: SIMD3(offsets),
                        matchesRotation: boolean(call, at: 4, default: true)
                    )
                    return .returned(.none)
                }
                return moveReference(key, to: target, call, world)
            }
        }
    }

    private static func moveReference(
        _ key: ReferenceKey, to target: ReferenceKey,
        _ call: PapyrusNativeCall, _ world: PapyrusWorldStateBridge
    ) -> PapyrusNativeResult {
        guard
            let movedPlacement = world.placement(of: key),
            let targetPlacement = world.placement(of: target)
        else { return failure(call, "MoveTo needs references the plugins place") }
        let moved = movedPlacement.state.transform
        let place = targetPlacement.state.transform
        let offsets = (1 ... 3).map { float(call, at: $0) ?? 0 }
        let matchRotation = boolean(call, at: 4, default: true)
        world.write(
            world.scriptMovedTransform(
                key,
                to: PlacedReference.Placement(
                    position: place.position + SIMD3<Float>(offsets),
                    rotation: matchRotation ? place.rotation : moved.rotation
                ),
                previous: moved
            ).erased,
            for: key
        )
        if
            let destination = targetPlacement.location,
            destination != movedPlacement.location
            || targetPlacement.worldspace != movedPlacement.worldspace
        {
            world.relocate(key, to: destination, worldspace: targetPlacement.worldspace)
        }
        return .returned(.none)
    }

    /// Without `abForceOpen`, only a player teammate opens.
    private static func installOpenInventory(into registry: inout PapyrusNativeRegistry) {
        withReference("Actor", "OpenInventory", into: &registry) { call, world, menus, key in
            let isTeammate = world.scriptedState(of: key)
                .flag(ScriptedStateName.playerTeammate)
            if
                key != .player,
                boolean(call, at: 0, default: false) || isTeammate == true
            {
                menus.openInventory(of: key)
            }
            return .returned(.none)
        }
    }

    private static func installMarkerNatives(into registry: inout PapyrusNativeRegistry) {
        withReference("ObjectReference", "AddToMap", into: &registry) { call, bridge, menus, key in
            let wasVisible = menus.isMapMarkerVisible(key)
            menus.addToMap(key, allowFastTravel: boolean(call, at: 0, default: false))
            if !wasVisible, menus.isMapMarkerVisible(key) {
                bridge.ports.presenter?.postWorldNotice(.mapMarkerAdded)
            }
            return .returned(.none)
        }
        withReference(
            "ObjectReference",
            "IsMapMarkerVisible",
            into: &registry
        ) { _, _, menus, key in
            .returned(.boolean(menus.isMapMarkerVisible(key)))
        }
        withReference(
            "ObjectReference",
            "CanFastTravelToMarker",
            into: &registry
        ) { _, _, menus, key in
            .returned(.boolean(menus.canFastTravel(to: key)))
        }
    }

    private static func installRaceNatives(into registry: inout PapyrusNativeRegistry) {
        withReference("Actor", "GetRace", into: &registry) { _, world, menus, key in
            guard
                let race = menus.race(of: key),
                let raceKey = world.referenceKey(forFormID: race),
                let handle = world.objectHandle(for: raceKey)
            else { return .returned(.none) }
            return .returned(.object(handle))
        }
        // "Change actors race and reload his art." None restores the original race.
        withReference("Actor", "SetRace", into: &registry) { call, world, menus, key in
            let race = objectArgument(call, at: 0).flatMap(world.referenceKey(for:))
                .flatMap { (key: ReferenceKey) -> FormID? in
                    guard case let .plugin(plugin, objectID) = key else { return nil }
                    return world.formIDResolver?.localFormID(
                        of: ResolvedFormID(plugin: plugin, objectID: objectID)
                    )
                }
            menus.setRace(of: key, to: race)
            return .returned(.none)
        }
    }

    private static func installIdentityNatives(into registry: inout PapyrusNativeRegistry) {
        installRaceNatives(into: &registry)
        for name in ["GetActorBase", "GetLeveledActorBase"] {
            withReference("Actor", name, into: &registry) { _, world, menus, key in
                var base = key == .player ? FormID(0x7) : world.baseObject(of: key)
                if name == "GetLeveledActorBase", key != .player, let placed = base {
                    base = menus.leveledBase(of: key, base: placed)
                }
                guard
                    let base, let baseKey = world.referenceKey(forFormID: base),
                    let handle = world.objectHandle(for: baseKey)
                else { return .returned(.none) }
                return .returned(.object(handle))
            }
        }
        withForm("ActorBase", "GetSex", into: &registry) { _, _, menus, form in
            .returned(.integer(Int32(menus.sex(ofBase: form) ?? -1)))
        }
        withForm("ActorBase", "GetRace", into: &registry) { _, world, menus, form in
            .returned(
                menus.race(ofBase: form)
                    .map { PapyrusNativeFunctions.InventoryNatives.formHandle($0, in: world) } ??
                    .none
            )
        }
        withForm("ActorBase", "IsUnique", into: &registry) { _, _, menus, form in
            .returned(.boolean(menus.recordFlags(ofBase: form)?.contains(.unique) == true))
        }
        // The record flag with what scripts and quest aliases changed.
        let actorFlags: [(String, ActorBase.Flags)] = [
            ("IsEssential", .essential), ("IsGhost", .ghost)
        ]
        for (name, flag) in actorFlags {
            scriptState("Actor", name, into: &registry) { _, world, key in
                .returned(.boolean(world.actorFlags(of: key)?.contains(flag) == true))
            }
        }
        withForm("ActorBase", "GetGiftFilter", into: &registry) { _, world, menus, form in
            .returned(
                menus.giftFilter(ofBase: form)
                    .map { PapyrusNativeFunctions.InventoryNatives.formHandle($0, in: world) } ??
                    .none
            )
        }
        withReference("ObjectReference", "GetVoiceType", into: &registry) { _, world, menus, key in
            let base = key == .player ? FormID(0x7) : world.baseObject(of: key)
            return .returned(base.flatMap(menus.voiceType(ofBase:)).map {
                PapyrusNativeFunctions.InventoryNatives.formHandle($0, in: world)
            } ?? .none)
        }
        withForm("Form", "GetName", into: &registry) { _, _, menus, form in
            .returned(.string(menus.name(of: form) ?? ""))
        }
    }

    private static func game(
        _ name: String,
        into registry: inout PapyrusNativeRegistry,
        body: @escaping @MainActor (PapyrusNativeCall, any PapyrusMenuBridge) -> PapyrusNativeResult
    ) {
        registry.register(PapyrusNativeFunction(
            scriptName: "Game",
            functionName: name
        ) { call, context in
            guard let menus = (context.world as? PapyrusWorldStateBridge)?.menus else {
                return failure(call, "\(name) needs the menu bridge")
            }
            return body(call, menus)
        })
    }

    private static func withReference(
        _ script: String, _ name: String,
        into registry: inout PapyrusNativeRegistry,
        body: @escaping @MainActor (
            PapyrusNativeCall, PapyrusWorldStateBridge, any PapyrusMenuBridge, ReferenceKey
        ) -> PapyrusNativeResult
    ) {
        registry.register(PapyrusNativeFunction(
            scriptName: script,
            functionName: name
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge, let menus = world.menus,
                let receiver = call.receiver, let key = world.referenceKey(for: receiver)
            else { return failure(call, "\(name) needs the menu bridge and a reference") }
            return body(call, world, menus, key)
        })
    }

    private static func withForm(
        _ script: String, _ name: String,
        into registry: inout PapyrusNativeRegistry,
        body: @escaping @MainActor (
            PapyrusNativeCall, PapyrusWorldStateBridge, any PapyrusMenuBridge, FormID
        ) -> PapyrusNativeResult
    ) {
        registry.register(PapyrusNativeFunction(
            scriptName: script,
            functionName: name
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge, let menus = world.menus,
                let receiver = call.receiver,
                case let .plugin(plugin, objectID)? = world.referenceKey(for: receiver),
                let form = world.formIDResolver?.localFormID(
                    of: ResolvedFormID(plugin: plugin, objectID: objectID)
                )
            else { return failure(call, "\(name) needs the menu bridge and a form") }
            return body(call, world, menus, form)
        })
    }
}
