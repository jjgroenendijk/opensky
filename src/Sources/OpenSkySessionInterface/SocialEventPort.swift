public import OpenSkyConditions
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyQuestsInterface

/// What the world adapters use of `SocialEventCoordinator`.
public protocol SocialEventPort: AnyObject {
    var state: SocialState { get }
    var sentCounts: [FourCC: Int] { get }
    var approachingSpeakers: Set<ReferenceKey> { get }
    func isWatchingCombat(_ actor: ReferenceKey) -> Bool
    /// Everybody that watches a fight stops.
    func endWatches()
    /// How far away a head tracks a target, by the size of its race.
    func headTrackReach(isLargeCreature: Bool) -> Float
    @discardableResult func requestConversation(
        speaker: ReferenceKey, partner: ReferenceKey, now: Double
    ) -> Bool
    func meetForScene(first: ReferenceKey, second: ReferenceKey, now: Double) -> Bool
    /// Nobody walks for the scene of this first actor.
    func isWalkRefused(first: ReferenceKey) -> Bool
    func sceneEnded(first: ReferenceKey, second: ReferenceKey)
    func storyEventAnswered(_ event: StoryEventData, startedQuest: Bool)
    func noteKill(victim: ReferenceKey, killer: ReferenceKey?)
    func reset()
    func restore(_ saved: SocialState)
    func tick() -> [SocialEventCommand]
}
