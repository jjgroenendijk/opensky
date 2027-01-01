// The crimes a script reports without a crime in play.
// See docs/skyrim/crime/script-alarms.md.

public import OpenSkyFormatsESM

/// The item or the actor that `SendStealAlarm` names.
nonisolated public struct AlarmedObject: Equatable, Sendable {
    public let reference: ReferenceKey
    /// Nil for an actor, such as a horse.
    public let stack: StolenStack?

    public init(reference: ReferenceKey, stack: StolenStack?) {
        self.reference = reference
        self.stack = stack
    }
}

@MainActor
public protocol CrimeScriptAlarms: AnyObject {
    /// `Actor.SendAssaultAlarm`: an assault on `actor` by the player, without a blow.
    /// - Returns: whether `actor` is ordered to fight the player now.
    func sendAssaultAlarm(from actor: ReferenceKey) -> Bool

    /// The member of `faction` that `Faction.SendAssaultAlarm` picks.
    func assaultAlarmMember(of faction: ReferenceKey) -> ReferenceKey?

    /// `Actor.SendTrespassAlarm`: `actor` catches `criminal`, whether it trespasses or not.
    func sendTrespassAlarm(from actor: ReferenceKey, against criminal: ReferenceKey)

    /// `ObjectReference.SendStealAlarm`: a theft of `object` by `thief`.
    func sendStealAlarm(of object: AlarmedObject, by thief: ReferenceKey)
}
