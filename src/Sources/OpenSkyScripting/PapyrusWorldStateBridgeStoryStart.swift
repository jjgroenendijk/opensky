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

    /// The parameters each event declares, in order.
    private func arguments(of event: StoryEventData) -> [PapyrusValue] {
        let (first, second) = (reference(event.actor1), reference(event.actor2))
        let place = location(event.location1)
        let form = form(event.form)
        let value1 = number(event.value1)
        let value2 = number(event.value2)
        return switch event.event {
        case "KILL": [first, second, place, value1, value2]
        case "ASSU", "ARRT", "TRES": [first, second, place, value1]
        case "CLOC": [first, place, location(event.location2)]
        case "SCPT": [self.form(event.keyword), place, first, second, value1, value2]
        case "ADIA", "AHEL": [place, first, second]
        case "AFAV": [place, first]
        case "AIPL", "REMP": [first, second, place, form, value1]
        case "CRFT": [second, place, self.form(event.createdObject)]
        case "LOCK": [first, second]
        case "INFC", "NVPE": [first, form]
        case "CURE": [form]
        case "DEAD": [first, second, place]
        case "SKIL": [.string(skillName(event.value1))]
        case "LEVL": [value1]
        case "CHRR": [first, second, value1, value2]
        case "INTM", "BRIB", "FLAT", "PRFV": [first]
        case "PFIN": [first, second, form, value1]
        case "JAIL": [first, form, place, value1]
        case "STIJ": [place, form, value1, value2]
        case "ESJA": [place, form]
        case "ADCR": [first, second, form, value1, value2]
        case "CAST": [first, second, place, form]
        default: []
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
