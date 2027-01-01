public import OpenSkyConditions
public import OpenSkyFormatsCore
public import OpenSkyQuestsInterface
public import OpenSkyScriptingInterface

/// What the world adapters use of `StoryManagerCoordinator`.
public protocol StoryManagerPort: PapyrusStoryQueue {
    associatedtype SocialEventCoordinator: SocialEventPort
    func send(_ event: StoryEventData, answer: ((Bool) -> Void)?)
    var newestEventNumber: UInt64 { get }
    func awaitEvent(_ number: UInt64, answer: @escaping (Bool) -> Void)
    var firedCounts: [FourCC: Int] { get }
    var recentEvents: [StoryEventData] { get }
    var recentRejections: [StoryRejectedQuest] { get }
    @discardableResult func runSessionStart() -> SessionStartReport
    var social: SocialEventCoordinator { get }
}
