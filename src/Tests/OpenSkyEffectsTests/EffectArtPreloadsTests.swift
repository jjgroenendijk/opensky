// The counted requests for the art of a spell
// (docs/skyrim/scripting/papyrus-spell-natives.md#preload).

@testable import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRendering
import Synchronization
import Testing

@MainActor
struct EffectArtPreloadsTests {
    /// Remembers each request, and fails it.
    nonisolated private final class Worker: AssetLoadWorking {
        let asked = Mutex<[String]>([])

        func submit(_ key: String, priority _: AssetLoadPriority) {
            asked.withLock { $0.append(key) }
        }

        func takeFinished() -> [AssetLoadCompletion<String, PreparedModel>] {
            asked.withLock { $0 }.map {
                AssetLoadCompletion(key: $0, result: .failure(AssetLoadFailure(reason: "none")))
            }
        }
    }

    private static let bolt = ReferenceKey.plugin(name: "base.esm", objectID: 1)
    private static let storm = ReferenceKey.plugin(name: "base.esm", objectID: 2)

    @Test func everyPreloadCountsAndTheLastUnloadLetsGo() {
        let worker = Worker()
        let preloads = EffectArtPreloads(worker: worker)
        preloads.release(Self.bolt)
        preloads.hold(["a.nif", "b.nif"], for: Self.bolt, in: nil)
        preloads.hold(["a.nif", "b.nif"], for: Self.bolt, in: nil)
        preloads.hold(["b.nif"], for: Self.storm, in: nil)
        #expect(worker.asked.withLock { $0 } == ["a.nif", "b.nif"], "a load runs once")
        #expect(preloads.count(of: Self.bolt) == 2)
        preloads.release(Self.bolt)
        #expect(preloads.count(of: Self.bolt) == 1)
        preloads.release(Self.bolt)
        preloads.release(Self.bolt)
        #expect(preloads.count(of: Self.bolt) == 0 && preloads.count(of: Self.storm) == 1)
        preloads.deliver(to: nil)
    }

    @Test func aSpellWithoutArtIsNotCounted() {
        let preloads = EffectArtPreloads(worker: Worker())
        preloads.hold([], for: Self.bolt, in: nil)
        #expect(preloads.count(of: Self.bolt) == 0)
    }
}
