// One builder per story-manager event that play fires. The member order follows
// the Creation Kit wiki event-data list of each event; docs/skyrim/quests/story-manager.md
// has the table and the sources.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// Takes the events that gameplay coordinators raise. The app forwards them to the
/// story manager.
@MainActor
public protocol StoryEventReporting: AnyObject {
    func reportStoryEvent(_ event: StoryEventData)
}

/// The `V1` crime type of `ARRT` and `ADCR` (<https://ck.uesp.net/wiki/Arrest_Event>).
nonisolated public enum StoryCrimeType: Int, Sendable {
    case steal, pickpocket, trespass, assault, murder, escapeJail, werewolf
}

/// The `V1` crime status of `KILL` (<https://ck.uesp.net/wiki/Kill_Actor_Event>).
nonisolated public enum StoryKillStatus: Int, Sendable {
    case notMurder, murder, reportedMurder
}

/// The `V1` of `AIPL` (<https://ck.uesp.net/wiki/Player_Add_Item>).
nonisolated public enum StoryAcquireType: Int, Sendable {
    case none, steal, buy, pickpocket, pickUp, container, deadBody
}

/// The `V1` of `REMP` (<https://ck.uesp.net/wiki/Player_Remove_Item>).
nonisolated public enum StoryRemoveType: Int, Sendable {
    case none, stolen, consumed, script, dropped, given, putInContainer
}

nonisolated extension StoryEventData {
    public static func kill(
        _ actors: (killer: ReferenceKey?, victim: ReferenceKey),
        location: ResolvedFormID?,
        status: StoryKillStatus,
        rankBeforeDeath: Int8
    ) -> StoryEventData {
        var event = StoryEventData(event: "KILL")
        event.actor1 = actors.victim
        event.actor2 = actors.killer
        event.location1 = location
        event.value1 = Float(status.rawValue)
        event.value2 = Float(rankBeforeDeath)
        return event
    }

    /// `V1` holds the skill's actor-value index. No vanilla condition reads it.
    public static func skillIncrease(skill: Int32) -> StoryEventData {
        var event = StoryEventData(event: "SKIL")
        event.actor1 = .player
        event.value1 = Float(skill)
        return event
    }

    public static func levelIncrease(level: Int) -> StoryEventData {
        var event = StoryEventData(event: "LEVL")
        event.actor1 = .player
        event.value1 = Float(level)
        return event
    }

    public static func craft(
        actor: ReferenceKey,
        workbench: ReferenceKey?,
        location: ResolvedFormID?,
        created: FormID?
    ) -> StoryEventData {
        var event = StoryEventData(event: "CRFT")
        event.actor1 = actor
        event.actor2 = workbench
        event.location1 = location
        event.createdObject = created
        return event
    }

    public static func arrest(
        guardActor: ReferenceKey,
        criminal: ReferenceKey,
        location: ResolvedFormID?,
        crime: StoryCrimeType
    ) -> StoryEventData {
        var event = StoryEventData(event: "ARRT")
        event.actor1 = guardActor
        event.actor2 = criminal
        event.location1 = location
        event.value1 = Float(crime.rawValue)
        return event
    }

    public static func jail(
        location: ResolvedFormID?,
        guardActor: ReferenceKey?,
        crimeFaction: ReferenceKey,
        gold: Int32
    ) -> StoryEventData {
        var event = StoryEventData(event: "JAIL")
        event.location1 = location
        event.actor1 = guardActor
        event.form = form(of: crimeFaction)
        event.value1 = Float(gold)
        return event
    }

    /// `ESJA` (<https://ck.uesp.net/wiki/Escape_Jail>). The player is `R1`.
    public static func escapeJail(
        location: ResolvedFormID?,
        crimeFaction: ReferenceKey
    ) -> StoryEventData {
        var event = StoryEventData(event: "ESJA")
        event.location1 = location
        event.actor1 = .player
        event.form = form(of: crimeFaction)
        return event
    }

    /// `STIJ` (<https://ck.uesp.net/wiki/OnStoryServedTime_-_Quest>).
    public static func servedTime(
        location: ResolvedFormID?,
        crimeFaction: ReferenceKey,
        gold: Int32,
        days: Int
    ) -> StoryEventData {
        var event = StoryEventData(event: "STIJ")
        event.location1 = location
        event.form = form(of: crimeFaction)
        event.value1 = Float(gold)
        event.value2 = Float(days)
        return event
    }

    public static func crimeGold(
        _ actors: (criminal: ReferenceKey, victim: ReferenceKey?),
        crimeFaction: ReferenceKey,
        gold: Int32,
        crime: StoryCrimeType
    ) -> StoryEventData {
        var event = StoryEventData(event: "ADCR")
        event.actor1 = actors.victim
        event.actor2 = actors.criminal
        event.form = form(of: crimeFaction)
        event.value1 = Float(gold)
        event.value2 = Float(crime.rawValue)
        return event
    }

    public static func assault(
        attacker: ReferenceKey,
        victim: ReferenceKey,
        location: ResolvedFormID?
    ) -> StoryEventData {
        var event = StoryEventData(event: "ASSU")
        event.actor1 = victim
        event.actor2 = attacker
        event.location1 = location
        event.value1 = Float(StoryCrimeType.assault.rawValue)
        return event
    }

    /// `NVPE`: an actor got a shout it did not know, or a voice power spell.
    public static func newVoicePower(actor: ReferenceKey, power: FormID?) -> StoryEventData {
        var event = StoryEventData(event: "NVPE")
        event.actor1 = actor
        event.form = power
        return event
    }

    /// `INFC`: `AddSpell` started a disease on an actor.
    public static func diseaseAdded(_ disease: FormID?, actor: ReferenceKey) -> StoryEventData {
        var event = StoryEventData(event: "INFC")
        event.actor1 = actor
        event.form = disease
        return event
    }

    /// `CURE`: `RemoveSpell` with a disease. It names no actor.
    public static func diseaseRemoved(_ disease: FormID?) -> StoryEventData {
        var event = StoryEventData(event: "CURE")
        event.form = disease
        return event
    }

    /// `PFIN`: the player pays the bounty of a crime faction, `R2` the guard who asked.
    public static func payFine(
        guardActor: ReferenceKey?, crimeFaction: ReferenceKey, bounty: Int32
    ) -> StoryEventData {
        var event = StoryEventData(event: "PFIN")
        event.actor1 = .player
        event.actor2 = guardActor
        event.form = form(of: crimeFaction)
        event.value1 = Float(bounty)
        return event
    }

    /// `TRES`: no witness when the player enters a cell, else the witness who reports it.
    public static func trespass(
        witness: ReferenceKey?, location: ResolvedFormID?, crimeGold: Int32
    ) -> StoryEventData {
        var event = StoryEventData(event: "TRES")
        event.actor1 = witness
        event.actor2 = .player
        event.location1 = location
        event.value1 = Float(crimeGold)
        return event
    }

    /// `QSTR`: a quest start that goes through the story manager's queue.
    public static func questStart(_ quest: FormID) -> StoryEventData {
        var event = StoryEventData(event: "QSTR")
        event.quest = quest
        return event
    }

    /// `F1` is the spell. The wiki lists only the caster and target; the vanilla
    /// `CAST` nodes test `F1` and fill aliases from `L1`.
    public static func castMagic(
        caster: ReferenceKey,
        target: ReferenceKey?,
        location: ResolvedFormID?,
        spell: FormID?
    ) -> StoryEventData {
        var event = StoryEventData(event: "CAST")
        event.actor1 = caster
        event.actor2 = target
        event.location1 = location
        event.form = spell
        return event
    }

    public static func relationshipRank(
        _ actor1: ReferenceKey,
        _ actor2: ReferenceKey,
        old: Int8,
        new: Int8
    ) -> StoryEventData {
        var event = StoryEventData(event: "CHRR")
        event.actor1 = actor1
        event.actor2 = actor2
        event.value1 = Float(old)
        event.value2 = Float(new)
        return event
    }

    /// `AIPL`, whose `L1` is the player's location. `owner` is an actor, never a base.
    public static func addItem(
        _ item: FormID,
        from container: ReferenceKey?,
        owner: ReferenceKey?,
        how: StoryAcquireType
    ) -> StoryEventData {
        var event = StoryEventData(event: "AIPL")
        event.actor1 = owner
        event.actor2 = container
        event.form = item
        event.value1 = Float(how.rawValue)
        return event
    }

    /// `REMP`, which the game sends only when the player drops something.
    public static func dropItem(
        _ item: FormID,
        reference: ReferenceKey?
    ) -> StoryEventData {
        var event = StoryEventData(event: "REMP")
        event.actor1 = .player
        event.actor2 = reference
        event.form = item
        event.value1 = Float(StoryRemoveType.dropped.rawValue)
        return event
    }

    /// A key as the FormID number conditions compare, in `Skyrim.esm` numbering.
    public static func form(of key: ReferenceKey) -> FormID? {
        guard case let .plugin(_, objectID) = key else { return nil }
        return FormID(objectID)
    }
}
