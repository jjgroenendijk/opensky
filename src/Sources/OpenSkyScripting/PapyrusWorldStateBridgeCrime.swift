// The crime half of `PapyrusWorldStateBridge`. Every operation goes through the
// session's `CrimeReporter`, the same path a witnessed theft takes. Without a
// reporter every native refuses.

import Foundation
import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.Crime {
    func showBarterMenu(for actor: ReferenceKey) -> (opened: Bool, text: String)? {
        guard let showBarterMenu = bridge.natives.crime.showBarterMenu else { return nil }
        return showBarterMenu(actor)
    }

    public func crimeGold(of faction: ReferenceKey) -> Int? {
        guard let reporter = bridge.natives.crime.crimeReporter?() else { return nil }
        return Int(reporter.crimeGold(of: faction))
    }

    public func crimeGold(of faction: ReferenceKey, violent: Bool) -> Int? {
        guard let reporter = bridge.natives.crime.crimeReporter?() else { return nil }
        return Int(reporter.crimeGold(of: faction, violent: violent))
    }

    @discardableResult
    public func modifyCrimeGold(of faction: ReferenceKey, by amount: Int, violent: Bool) -> Int? {
        guard let reporter = bridge.natives.crime.crimeReporter?() else { return nil }
        return Int(reporter.modifyCrimeGold(
            by: Int32(clamping: amount), violent: violent, of: faction
        ))
    }

    @discardableResult
    public func setCrimeGold(of faction: ReferenceKey, to gold: Int, violent: Bool) -> Int? {
        guard let reporter = bridge.natives.crime.crimeReporter?() else { return nil }
        return Int(reporter.setCrimeGold(
            Int32(clamping: gold), violent: violent, of: faction
        ))
    }

    /// `Actor.SendAssaultAlarm`, with the order to fight. Nil without a crime runtime.
    @discardableResult
    public func sendAssaultAlarm(from actor: ReferenceKey) -> Bool? {
        guard let alarms = bridge.natives.crime.scriptAlarms?() else { return nil }
        bridge.natives.crime.noteAttackSeen?(actor)
        guard alarms.sendAssaultAlarm(from: actor), !isRestrained(actor) else { return false }
        return bridge.startActorCombat(actor, target: bridge.playerKey)
    }

    /// `Faction.SendAssaultAlarm`: false when no member can sound the alarm.
    @discardableResult
    func sendAssaultAlarm(fromMemberOf faction: ReferenceKey) -> Bool? {
        guard let alarms = bridge.natives.crime.scriptAlarms?() else { return nil }
        guard let member = alarms.assaultAlarmMember(of: faction) else { return false }
        sendAssaultAlarm(from: member)
        return true
    }

    /// False without a crime runtime.
    @discardableResult
    public func sendTrespassAlarm(from actor: ReferenceKey, against criminal: ReferenceKey)
        -> Bool
    {
        guard let alarms = bridge.natives.crime.scriptAlarms?() else { return false }
        if
            criminal == bridge.playerKey
            || bridge.scriptedState(of: criminal).flag(ScriptedStateName.playerTeammate) == true
        {
            bridge.natives.crime.noteAttackSeen?(actor)
        }
        alarms.sendTrespassAlarm(from: actor, against: criminal)
        return true
    }

    private func isRestrained(_ actor: ReferenceKey) -> Bool {
        bridge.scriptedState(of: actor).flag(ScriptedStateName.restrained) == true
    }

    /// The first actor that detects the player calls the werewolf crime
    /// (<https://ck.uesp.net/wiki/SendWereWolfTransformation_-_Game>), while
    /// `Game.SetBeastForm` is on.
    /// - Returns: the bounty accrued, zero when nobody reports it, or nil without a crime runtime.
    @discardableResult
    func sendWerewolfTransformation() -> Int? {
        guard let reporter = bridge.natives.crime.crimeReporter?() else { return nil }
        guard bridge.scriptedState(of: bridge.playerKey).flag(ScriptedStateName.beastForm) == true
        else { return 0 }
        return Int(reporter.reportWerewolfTransformation(by: bridge.playerKey)?.gold ?? 0)
    }

    /// False without a crime runtime.
    @discardableResult
    func sendStealAlarm(on reference: ReferenceKey, thief: ReferenceKey) -> Bool {
        guard let alarms = bridge.natives.crime.scriptAlarms?() else { return false }
        let references = bridge.ports.references
        let placed = references?.referenceEntry(key: reference)?.placedReference
            ?? references?.pluginPlacement(of: reference)?.entry.placedReference
        alarms.sendStealAlarm(
            of: AlarmedObject(reference: reference, stack: placed.map {
                StolenStack(item: $0.base, count: max(1, $0.itemCount ?? 1))
            }),
            by: thief
        )
        return true
    }
}

extension PapyrusWorldStateBridge.Crime: PapyrusWorldCrimeBridge {}
