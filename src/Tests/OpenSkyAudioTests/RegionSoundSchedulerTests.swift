import OpenSkyAudio
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import Testing

struct RegionSoundSchedulerTests {
    private let wind = RegionSound(entry: AmbienceBed.Entry(sound: FormID(1)))
    private let rain = RegionSound(entry: AmbienceBed.Entry(sound: FormID(4)))
    private let gust = RegionSound(entry: AmbienceBed.Entry(sound: FormID(2), chance: 0.5))

    /// Seeded, with `sounds` as its list.
    private func makeScheduler(_ sounds: [RegionSound], seed: UInt64 = 7) -> RegionSoundScheduler {
        var scheduler = RegionSoundScheduler(seed: seed)
        scheduler.replace(sounds)
        return scheduler
    }

    @Test func theChanceDecidesWhatLoops() {
        #expect(wind.loops)
        #expect(RegionSound(entry: AmbienceBed.Entry(sound: FormID(1), chance: 2)).loops)
        #expect(!gust.loops)
    }

    @Test func aCheckStartsOneNewSoundAtMost() {
        var scheduler = makeScheduler([wind, rain])
        let first = scheduler.advance(deltaTime: 0) { _ in true }
        #expect(first.startLoop == FormID(1))
        #expect(scheduler.playingLoops == [FormID(1)])
        // Exactly 500 ms is not yet enough.
        #expect(scheduler.advance(deltaTime: 0.5) { _ in true } == RegionSoundCommands())
        let second = scheduler.advance(deltaTime: 0.01) { _ in true }
        #expect(second.startLoop == FormID(4))
        #expect(second.fadeLoops.isEmpty)
        #expect(scheduler.advance(deltaTime: 1) { _ in true }.startLoop == nil)
    }

    /// The gust of the Helgen road starts in chance x 0.5 of the checks.
    @Test func aOneShotStartsInHalfItsChanceOfTheChecks() {
        var scheduler = makeScheduler([gust], seed: 11)
        let plays = (0 ..< 1000).count { _ in
            scheduler.advance(deltaTime: 1) { _ in true }.oneShot == FormID(2)
        }
        #expect((200 ... 300).contains(plays))
    }

    @Test func aLoopThatStartsLeavesNoRoomForAOneShot() {
        let sure = RegionSound(entry: AmbienceBed.Entry(sound: FormID(3), chance: 0.999))
        for seed in UInt64(1) ... 20 {
            var scheduler = makeScheduler([wind, sure], seed: seed)
            #expect(scheduler.advance(deltaTime: 0) { _ in true }.oneShot == nil)
        }
    }

    @Test func anEmptyListFadesTheLoopsQuickly() {
        var scheduler = makeScheduler([wind])
        _ = scheduler.advance(deltaTime: 0) { _ in true }
        let commands = scheduler.advance(deltaTime: 1) { _ in false }
        #expect(commands.fadeLoops == [FormID(1)])
        #expect(commands.fadeSeconds == 0.3)
        #expect(scheduler.playingLoops.isEmpty)
    }

    @Test func oneBlockedLoopFadesSlowlyWhileAnotherSoundMayPlay() {
        var scheduler = makeScheduler([wind, rain])
        _ = scheduler.advance(deltaTime: 0) { _ in true }
        let commands = scheduler.advance(deltaTime: 1) { $0 == rain }
        #expect(commands.fadeLoops == [FormID(1)])
        #expect(commands.fadeSeconds == 8)
        #expect(scheduler.playingLoops == [FormID(4)])
    }

    @Test func aNewListKeepsTheLoopItShares() {
        var scheduler = makeScheduler([wind])
        _ = scheduler.advance(deltaTime: 0) { _ in true }
        scheduler.replace([rain, wind])
        let commands = scheduler.advance(deltaTime: 1) { _ in true }
        #expect(commands.fadeLoops.isEmpty)
        #expect(commands.startLoop == FormID(4))
        scheduler.replace([rain])
        #expect(scheduler.advance(deltaTime: 1) { _ in true }.fadeLoops == [FormID(1)])
    }

    @Test func aStoppedListStartsAgainAtTheNextStep() {
        var scheduler = makeScheduler([wind])
        _ = scheduler.advance(deltaTime: 0) { _ in true }
        scheduler.stopAll()
        #expect(scheduler.advance(deltaTime: 0) { _ in true }.startLoop == FormID(1))
    }

    @Test func aOneShotPlaysAroundTheListener() {
        var scheduler = RegionSoundScheduler(seed: 5)
        let places = (0 ..< 200).map { _ in scheduler.place(around: SIMD3(1000, 2000, 10)) }
        #expect(places.allSatisfy { (100 ... 650).contains(abs($0.x - 1000)) })
        #expect(Set(places.map(\.y)) == [1900, 2100])
        #expect(places.allSatisfy { $0.z == 266 })
        #expect(places.contains { $0.x < 1000 } && places.contains { $0.x > 1000 })
    }

    @Test func pickStaysInsideTheList() {
        var scheduler = RegionSoundScheduler(seed: 3)
        let picks = (0 ..< 100).map { _ in scheduler.pick(count: 3) }
        #expect(Set(picks) == [0, 1, 2])
        #expect(scheduler.pick(count: 0) == 0)
    }
}
