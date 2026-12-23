public import OpenSkyConditions
public import OpenSkyFormatsCore
public import OpenSkyQuestsInterface

/// What the world adapters use of `StoryManagerCoordinator`.
public protocol StoryManagerPort: AnyObject {
    associatedtype SocialEventCoordinator: SocialEventPort
    func send(_ event: StoryEventData, answer: ((Bool) -> Void)?)
    func beginQueueFrame()
    var queueHasTime: Bool { get }
    var queuedEventCount: Int { get }
    var newestEventNumber: UInt64 { get }
    func awaitEvent(_ number: UInt64, answer: @escaping (Bool) -> Void)
    func walkQueue()
    var firedCounts: [FourCC: Int] { get }
    var recentEvents: [StoryEventData] { get }
    var recentRejections: [StoryRejectedQuest] { get }
    @discardableResult func runSessionStart() -> SessionStartReport
    var social: SocialEventCoordinator { get }
}
