// The shared off-main asset loader over an immediate worker and a serial one.

import Foundation
@testable import OpenSkyGameData
import Synchronization
import Testing

nonisolated private struct MissingAsset: Error, CustomStringConvertible {
    var description: String {
        "missing"
    }
}

nonisolated private final class LoadCounter: Sendable {
    let loads = Mutex([String]())

    func load(_ key: String) throws -> Int {
        loads.withLock { $0.append(key) }
        guard key != "bad" else { throw MissingAsset() }
        return key.count
    }
}

@MainActor
struct AssetLoaderTests {
    private static func immediate(_ counter: LoadCounter) -> AssetLoader<String, Int> {
        AssetLoader(worker: ImmediateAssetLoadWorker(load: counter.load))
    }

    @Test func aValueArrivesAtTheDrainAfterItsRequest() {
        let counter = LoadCounter()
        let loader = Self.immediate(counter)
        #expect(loader.value(for: "abc") == nil)
        #expect(loader.pendingCount == 1)
        #expect(loader.drain() == ["abc"])
        #expect(loader.value(for: "abc") == 3)
        #expect(loader.pendingCount == 0)
    }

    @Test func aKeyIsPostedOnceWhileItLoads() {
        let counter = LoadCounter()
        let loader = Self.immediate(counter)
        _ = loader.state(of: "abc")
        _ = loader.state(of: "abc")
        loader.prefetch("abc")
        loader.drain()
        _ = loader.state(of: "abc")
        #expect(counter.loads.withLock { $0 } == ["abc"])
    }

    @Test func aFailureIsRememberedAndNotLoadedAgain() {
        let counter = LoadCounter()
        let loader = Self.immediate(counter)
        _ = loader.state(of: "bad")
        loader.drain()
        guard case let .failed(failure) = loader.state(of: "bad") else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.reason == "missing")
        loader.prefetch("bad")
        #expect(loader.failureCount == 1)
        #expect(counter.loads.withLock { $0 } == ["bad"])
    }

    @Test func evictionDropsValuesButKeepsFailures() {
        let loader = Self.immediate(LoadCounter())
        _ = loader.state(of: "abc")
        _ = loader.state(of: "bad")
        loader.drain()
        loader.evict { _ in true }
        #expect(loader.readyCount == 0)
        #expect(loader.failureCount == 1)
    }

    /// The queue holds still until every load is posted, so only the priority sets the order.
    @Test func theSerialWorkerTakesTheMostUrgentLoadFirst() {
        let counter = LoadCounter()
        let queue = DispatchQueue(label: "asset-loader-test")
        queue.suspend()
        let worker = SerialAssetLoadWorker(queue: queue, load: counter.load)
        worker.submit("last", priority: .prefetch)
        worker.submit("later", priority: .background)
        worker.submit("now", priority: .needed)
        queue.resume()
        queue.sync {}
        #expect(counter.loads.withLock { $0 } == ["now", "later", "last"])
    }

    /// Workers with one queue load in one order, and equal loads in the order they came.
    @Test func workersOfOneQueueShareTheirOrder() {
        let counter = LoadCounter()
        let serial = DispatchQueue(label: "asset-loader-test")
        serial.suspend()
        let queue = OrderedLoadQueue(serial)
        let workers = (0 ..< 2).map { _ in SerialAssetLoadWorker(queue: queue, load: counter.load) }
        workers[0].submit("idle", priority: .ahead(rank: 4))
        workers[1].submit("weapon", priority: .ahead(rank: 1))
        workers[0].submit("weapon too", priority: .ahead(rank: 1))
        workers[1].submit("warm", priority: .prefetch)
        workers[0].submit("now", priority: .needed)
        serial.resume()
        serial.sync {}
        #expect(counter.loads.withLock { $0 } == ["now", "weapon", "weapon too", "idle", "warm"])
        #expect(workers.map { $0.takeFinished().count } == [3, 2])
    }

    @Test func theSerialWorkerHandsResultsToALaterDrain() async {
        let loader = AssetLoader<String, Int> { $0.count }
        #expect(loader.value(for: "abcd") == nil)
        for _ in 0 ..< 1000 where loader.value(for: "abcd") == nil {
            loader.drain()
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(loader.value(for: "abcd") == 4)
    }
}
