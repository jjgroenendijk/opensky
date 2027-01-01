// The actors with full AI processing, in the order a story event's owner search reads them
// (docs/skyrim/quests/story-manager.md#items-the-player-gets-and-drops).

import OpenSkyFormatsESM

nonisolated struct FullAIActorList: Equatable, Sendable {
    private(set) var actors: [ReferenceKey] = []

    /// A new actor goes to the end. The last actor takes the place of one that leaves.
    /// - Returns: the actors that joined.
    @discardableResult
    mutating func update(to present: Set<ReferenceKey>) -> Set<ReferenceKey> {
        var index = 0
        while index < actors.count {
            guard !present.contains(actors[index]) else {
                index += 1
                continue
            }
            actors.swapAt(index, actors.count - 1)
            actors.removeLast()
        }
        let joined = present.subtracting(actors)
        actors += joined.sorted()
        return joined
    }
}
