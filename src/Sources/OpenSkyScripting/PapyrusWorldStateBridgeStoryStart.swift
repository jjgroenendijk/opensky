// The `OnStory*` event a quest's scripts hear when a story-manager event started it.
// Each signature is the Creation Kit wiki page of the event, for example
// "OnStoryKillActor - Quest"; docs/skyrim/quests/story-manager.md maps the event data.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface

extension PapyrusWorldStateBridge.StoryEvents {
    /// Queues the event on the quest's scripts. An event with no Papyrus twin sends nothing.
    @discardableResult
    public func queueStoryStartEvent(quest id: FormID, event: StoryEventData) -> Int {
        guard
            let world = bridge.world,
            let key = bridge.questRuntime?.quests.key(for: id),
            let start = storyStartEvent(event)
        else { return 0 }
        return world.scriptEvents.queueActorEvent(start.name, on: key, arguments: start.arguments)
    }

    private func storyStartEvent(
        _ event: StoryEventData
    ) -> (name: String, arguments: [PapyrusValue])? {
        PapyrusEngineEvents.storyStarts[event.event].map { ($0, arguments(of: event)) }
    }

    private func arguments(of event: StoryEventData) -> [PapyrusValue] {
        (StoryStartArgument.lists[event.event] ?? []).map { argument in
            switch argument {
            case .actor1: reference(event.actor1)
            case .actor2: reference(event.actor2)
            case .location1: location(event.location1)
            case .location2: location(event.location2)
            case .form: form(event.form)
            case .keyword: form(event.keyword)
            case .createdObject: form(event.createdObject)
            case .value1: number(event.value1)
            case .value2: number(event.value2)
            case .skillName: .string(skillName(event.value1))
            }
        }
    }

    private func number(_ value: Float) -> PapyrusValue {
        .integer(Int32(clamping: Int(value)))
    }

    private func skillName(_ index: Float) -> String {
        ActorValueIdentity.scriptName(at: Int32(index)) ?? ""
    }

    private func reference(_ key: ReferenceKey?) -> PapyrusValue {
        key.flatMap(bridge.objectHandle(for:)).map { .object($0) } ?? .none
    }

    private func location(_ id: ResolvedFormID?) -> PapyrusValue {
        reference(id.map(ReferenceKey.init(resolved:)))
    }

    private func form(_ id: FormID?) -> PapyrusValue {
        reference(id.flatMap(bridge.referenceKey(forFormID:)))
    }
}

/// A field of the event data that a start event passes on.
nonisolated private enum StoryStartArgument {
    case actor1, actor2, location1, location2, form, keyword, createdObject
    case value1, value2, skillName

    /// The parameters each event declares, in order.
    static let lists: [FourCC: [Self]] = [
        "KILL": [.actor1, .actor2, .location1, .value1, .value2],
        "ASSU": [.actor1, .actor2, .location1, .value1],
        "ARRT": [.actor1, .actor2, .location1, .value1],
        "TRES": [.actor1, .actor2, .location1, .value1],
        "CLOC": [.actor1, .location1, .location2],
        "SCPT": [.keyword, .location1, .actor1, .actor2, .value1, .value2],
        "ADIA": [.location1, .actor1, .actor2],
        "AHEL": [.location1, .actor1, .actor2],
        "AFAV": [.location1, .actor1],
        "AIPL": [.actor1, .actor2, .location1, .form, .value1],
        "REMP": [.actor1, .actor2, .location1, .form, .value1],
        "CRFT": [.actor2, .location1, .createdObject],
        "LOCK": [.actor1, .actor2],
        "INFC": [.actor1, .form],
        "NVPE": [.actor1, .form],
        "CURE": [.form],
        "DEAD": [.actor1, .actor2, .location1],
        "SKIL": [.skillName],
        "LEVL": [.value1],
        "CHRR": [.actor1, .actor2, .value1, .value2],
        "INTM": [.actor1],
        "BRIB": [.actor1],
        "FLAT": [.actor1],
        "PRFV": [.actor1],
        "PFIN": [.actor1, .actor2, .form, .value1],
        "JAIL": [.actor1, .form, .location1, .value1],
        "STIJ": [.location1, .form, .value1, .value2],
        "ESJA": [.location1, .form],
        "ADCR": [.actor1, .actor2, .form, .value1, .value2],
        "CAST": [.actor1, .actor2, .location1, .form]
    ]
}
