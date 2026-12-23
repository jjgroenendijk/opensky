// `DialogueFragmentDispatching` for the session: joins a chosen response to the
// Papyrus scripts that carry its result. Without a world runtime it returns an
// empty list, which `DialogueRuntime` counts. A quest-stage result reaches
// `QuestRuntime` through the `SetStage` native, so stage rules apply unchanged.

import Foundation
public import OpenSkyDialogueInterface
public import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusWorldStateBridge {
    public var isLineEndRunning: Bool {
        world?.fragmentRuns.isLineEndRunning == true
    }

    /// The dialogue and scene fragment dispatcher. A class, because the dialogue
    /// runtime holds its dispatcher as an object; weak, because the bridge owns it.
    public final class Fragments: DialogueFragmentDispatching, SceneFragmentDispatching {
        weak var bridge: PapyrusWorldStateBridge?

        init(bridge: PapyrusWorldStateBridge) {
            self.bridge = bridge
        }

        @discardableResult
        public func runTopicInfoFragments(
            of info: TopicInfo,
            key: ReferenceKey,
            phase: TopicInfoFragmentPhase,
            context: TopicInfoFragmentContext
        ) -> [String] {
            guard let bridge, let world = bridge.world else { return [] }
            return world.fragmentRuns.queueTopicInfoFragment(
                of: info,
                key: key,
                phase: phase,
                context: context,
                formIDResolver: bridge.formIDResolver ?? FormIDResolver(pluginName: "", masters: [])
            )
        }

        public func isTopicInfoFragmentRunning(
            of info: TopicInfo, key: ReferenceKey, phase: TopicInfoFragmentPhase
        ) -> Bool {
            guard let fragment = info.script.infoFragments?.fragment(phase) else { return false }
            return bridge?.world?.fragmentRuns.isFragmentRunning(
                PapyrusInstanceKey(reference: key, scriptName: fragment.scriptName),
                functionName: fragment.functionName
            ) ?? false
        }

        @discardableResult
        public func runSceneFragment(
            of scene: Scene,
            key: ReferenceKey,
            scriptName: String,
            functionName: String
        ) -> Bool {
            guard let bridge, let world = bridge.world else { return false }
            return world.fragmentRuns.queueSceneFragment(
                of: scene,
                key: key,
                fragment: (scriptName, functionName),
                formIDResolver: bridge.formIDResolver ?? FormIDResolver(pluginName: "", masters: [])
            )
        }

        public func isSceneFragmentRunning(
            key: ReferenceKey, scriptName: String, functionName: String
        ) -> Bool {
            bridge?.world?.fragmentRuns.isFragmentRunning(
                PapyrusInstanceKey(reference: key, scriptName: scriptName),
                functionName: functionName
            ) ?? false
        }
    }
}
