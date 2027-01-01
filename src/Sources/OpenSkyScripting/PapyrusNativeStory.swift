// `Keyword.SendStoryEvent` and the `Scene` natives. The receiver is a base form,
// mapped back to its FormID through the session resolver. The story manager and
// the scene runtime answer through `PapyrusStoryBridge`, which the app sets.
// See docs/skyrim/quests/story-manager.md and docs/skyrim/dialogue/scenes.md.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.StoryNatives {
    public static func installStory(into registry: inout PapyrusNativeRegistry) {
        // `SendStoryEvent(Location akLoc = None, ObjectReference akRef1 = None,
        // ObjectReference akRef2 = None, int aiValue1 = 0, int aiValue2 = 0)`.
        registerStory(&registry, script: "Keyword", "SendStoryEvent") { call, world, keyword in
            guard takesStoryEvents(world) else { return failure(call, earlyEventError) }
            let event = storyEvent(call, world: world, keyword: keyword)
            world.ports.story?.sendStoryEvent(event, answer: nil)
            return .returned(.none)
        }
        registerStory(
            &registry, script: "Keyword", "SendStoryEventAndWait"
        ) { call, world, keyword in
            guard takesStoryEvents(world) else { return failure(call, earlyEventError) }
            let event = storyEvent(call, world: world, keyword: keyword)
            guard let story = world.ports.story, let runtime = world.world else {
                return .returned(.boolean(false))
            }
            return runtime.questRuns.awaitStoryWalk {
                story.sendStoryEvent(event, answer: $0)
                return story.newestStoryEventNumber
            }
        }
        // `Start()` and `ForceStart()`.
        for (name, force) in [("Start", false), ("ForceStart", true)] {
            registerStory(&registry, script: "Scene", name) { _, world, scene in
                _ = world.ports.story?.startScene(scene, force: force)
                return .returned(.none)
            }
        }
        registerStory(&registry, script: "Scene", "Stop") { _, world, scene in
            world.ports.story?.stopScene(scene)
            return .returned(.none)
        }
        registerStory(&registry, script: "Scene", "IsPlaying") { _, world, scene in
            .returned(.boolean(world.ports.story?.isScenePlaying(scene) ?? false))
        }
        installSay(into: &registry)
        // `Scene GetCurrentScene()`.
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference", functionName: "GetCurrentScene"
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge,
                let story = world.ports.story,
                let key = call.receiver.flatMap(world.referenceKey(for:))
            else { return failure(call, "GetCurrentScene needs a reference and the scene runtime") }
            return .returned(
                story.currentScene(of: key)
                    .map { PapyrusNativeFunctions.InventoryNatives.formHandle($0, in: world) } ??
                    .none
            )
        })
    }

    /// `Say(Topic akTopicToSay, Actor akActorToSpeakAs = None, bool abSpeakInPlayersHead)`.
    /// An actor speaks as itself; another reference may speak as `akActorToSpeakAs`.
    private static func installSay(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference", functionName: "Say"
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge,
                let speaker = call.receiver.flatMap(world.referenceKey(for:))
            else { return noObject(call, "Say needs a world runtime and a reference") }
            guard
                let handle = objectArgument(call, at: 0),
                case let .plugin(plugin, objectID)? = world.referenceKey(for: handle),
                let topic = world.formIDResolver?.localFormID(
                    of: ResolvedFormID(plugin: plugin, objectID: objectID)
                )
            else {
                context.log.append("cannot speak a None topic info")
                return .returned(.none)
            }
            let other = objectArgument(call, at: 1).flatMap { world.referenceKey(for: $0) }
            guard let story = world.ports.story else {
                return .deviated(.none, .stubbed)
            }
            story.sayTopicLine(
                topic: topic, speaker: speaker, speakAs: other,
                inPlayersHead: boolean(call, at: 2, default: false)
            )
            return .returned(.none)
        })
    }

    static let earlyEventError =
        "Cannot SendStoryEvent before start up quests have been initialized."

    /// False until the start-game pass of a new game is done
    /// (docs/skyrim/quests/story-manager.md#events-before-the-start-game-pass).
    private static func takesStoryEvents(_ world: PapyrusWorldStateBridge) -> Bool {
        world.worldState.component(StoryManagerState.self, for: .player)?.isNewGamePassDone == true
    }

    private static func storyEvent(
        _ call: PapyrusNativeCall,
        world: PapyrusWorldStateBridge,
        keyword: FormID
    ) -> StoryEventData {
        var event = StoryEventData(event: "SCPT")
        event.keyword = keyword
        if
            let handle = objectArgument(call, at: 0),
            case let .plugin(name, objectID)? =
            world.referenceKey(for: handle)
        {
            event.location1 = ResolvedFormID(plugin: name, objectID: objectID)
        }
        event.actor1 = objectArgument(call, at: 1)
            .flatMap { world.referenceKey(for: $0) }
        event.actor2 = objectArgument(call, at: 2)
            .flatMap { world.referenceKey(for: $0) }
        event.value1 = integer(call, at: 3).map(Float.init) ?? 0
        event.value2 = integer(call, at: 4).map(Float.init) ?? 0
        return event
    }

    /// Resolves the receiver to its FormID, or fails with the reason.
    private static func registerStory(
        _ registry: inout PapyrusNativeRegistry,
        script: String,
        _ name: String,
        body: @escaping @MainActor (
            PapyrusNativeCall, PapyrusWorldStateBridge, FormID
        ) -> PapyrusNativeResult
    ) {
        let native = PapyrusNativeFunction(
            scriptName: script,
            functionName: name
        ) { call, context in
            guard
                let world = context.world as? PapyrusWorldStateBridge,
                let receiver = call.receiver,
                case let .plugin(plugin, objectID)? = world.referenceKey(for: receiver),
                let formID = world.formIDResolver?.localFormID(
                    of: ResolvedFormID(plugin: plugin, objectID: objectID)
                )
            else {
                return noObject(
                    call,
                    "\(call.functionName) needs a world runtime and a form receiver"
                )
            }
            return body(call, world, formID)
        }
        registry.register(native)
    }
}
