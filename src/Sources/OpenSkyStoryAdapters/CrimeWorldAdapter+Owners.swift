// The cell, zone, and teammate reads behind ownership and who answers for a crime
// (docs/skyrim/crime/bounty.md#ownership).

import OpenSkyConditions
import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension CrimeWorldAdapter {
    public func cellRecord(at location: CellSceneLocation) -> FormID? {
        game.streamer.residentScene(at: location)?.referenceCell?.cell
    }

    public func cellZoneLink(at location: CellSceneLocation) -> (link: FormID, plugin: String)? {
        sessionReads.cellZoneLink(at: location)
    }

    public func takesOnlyOwnOwner(_ key: ReferenceKey) -> Bool {
        sessionReads.takesOnlyOwnOwner(key)
    }

    public func isUnconscious(_ key: ReferenceKey) -> Bool {
        game.worldState.component(ScriptedReferenceState.self, for: key)?
            .flag(ScriptedStateName.unconscious) == true
    }

    public func isAttackedOnSight(_ key: ReferenceKey) -> Bool {
        game.worldState.component(ScriptedReferenceState.self, for: key)?
            .flag(ScriptedStateName.attackedOnSight) == true
    }

    public func commander(of key: ReferenceKey) -> ReferenceKey? {
        game.magic.commanded.first { $0.actor == key }?.caster
    }

    public func isPlayerTeammate(_ key: ReferenceKey) -> Bool {
        game.worldState.component(ScriptedReferenceState.self, for: key)?
            .flag(ScriptedStateName.playerTeammate) == true
    }
}

extension CrimeSessionReads {
    /// The cell's `XEZN`, or outside the worldspace's when the cell has none.
    func cellZoneLink(at location: CellSceneLocation) -> (link: FormID, plugin: String)? {
        guard
            let scene = game.streamer.residentScene(at: location),
            let zone = scene.encounterZone, let plugin = scene.ownerPluginName
        else { return nil }
        return (zone, plugin)
    }

    func takesOnlyOwnOwner(_ key: ReferenceKey) -> Bool {
        guard
            let entry = game.streamer.referenceEntry(key: key),
            let location = game.streamer.cellLocation(of: key),
            let action = game.streamer.residentScene(at: location)?
                .interactions[entry.formID]?.action
        else { return false }
        return action == .activate || action == .open || action == .use
    }
}
