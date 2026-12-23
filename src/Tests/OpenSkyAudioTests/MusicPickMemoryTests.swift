// How a music type picks its next track (docs/skyrim/audio/music.md#playlists).

@testable import OpenSkyAudio
import OpenSkyFormatsCore
import Testing

struct MusicPickMemoryTests {
    private static func selection(cycles: Bool, maintains: Bool = true) -> MusicSelection {
        var selection = MusicSelection(
            state: .exploration, musicType: nil, editorID: nil,
            tracks: ["A", "B", "C"].map { PlayableMusicTrack(editorID: $0, path: $0) },
            advance: cycles ? .cycle : .repeatCurrent, crossfadeSeconds: 4
        )
        selection.cyclesTracks = cycles
        selection.maintainsTrackOrder = maintains
        return selection
    }

    /// The page's example: A fails at the first pick and keeps its place.
    @Test func aCyclingTypeKeepsFailingTracksInTheirPlace() {
        var generator = SplitMix64(seed: 1)
        var memory = MusicPickMemory()
        let selection = Self.selection(cycles: true)
        memory.start(selection, using: &generator)
        #expect(memory.pick(from: selection, using: &generator) { $0.path != "A" } == 1)
        #expect(memory.pick(from: selection, using: &generator) { _ in true } == 0)
        memory.start(selection, using: &generator)
        #expect(memory.pick(from: selection, using: &generator) { _ in true } == 2)
        #expect(memory.pick(from: selection, using: &generator) { _ in true } == nil)
        memory.start(selection, using: &generator)
        #expect(memory.pick(from: selection, using: &generator) { _ in true } == 0)
    }

    @Test func aShuffledOrderHoldsEveryTrackOnce() {
        var generator = SplitMix64(seed: 3)
        var orders: Set<[Int]> = []
        for _ in 0 ..< 30 {
            var memory = MusicPickMemory()
            let selection = Self.selection(cycles: true, maintains: false)
            memory.start(selection, using: &generator)
            let order = (0 ..< 3).compactMap { _ in
                memory.pick(from: selection, using: &generator) { _ in true }
            }
            #expect(order.sorted() == [0, 1, 2])
            orders.insert(order)
        }
        #expect(orders.count > 1)
    }

    @Test func aRandomPickLeavesOutTheLastTrackUnlessNothingElsePasses() {
        var generator = SplitMix64(seed: 5)
        var memory = MusicPickMemory()
        let selection = Self.selection(cycles: false)
        var last = 0
        for _ in 0 ..< 20 {
            let pick = memory.pick(from: selection, using: &generator) { _ in true }
            #expect(pick != nil && pick != last, "the first track counts as the last one")
            last = pick ?? last
        }
        let lastPath = selection.tracks[last].path
        #expect(
            memory.pick(from: selection, using: &generator) { $0.path == lastPath } == last
        )
        #expect(memory.pick(from: selection, using: &generator) { _ in false } == nil)
    }
}
