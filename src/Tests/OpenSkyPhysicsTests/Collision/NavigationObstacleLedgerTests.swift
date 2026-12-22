// When each obstacle piece is cut into the navmesh again
// (docs/skyrim/formats/navmesh.md#obstacle-references).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import simd
import Testing

struct NavigationObstacleLedgerTests {
    private static func piece(_ id: UInt32, x: Float) -> NavigationObstaclePiece {
        NavigationObstaclePiece(
            reference: FormID(id),
            bounds: ModelBounds(min: .zero, max: SIMD3(1, 1, 1)),
            transform: MatrixMath.translation(SIMD3(x, 0, 0))
        )
    }

    /// The gate was cut a second ago and the cart just now, so only the gate is cut again.
    @Test func eachPieceWaitsForItsOwnSecond() {
        var ledger = NavigationObstacleLedger()
        let gate = Self.piece(1, x: 0)
        let firstCut = ledger.update(moving: [gate], settled: [])
        #expect(firstCut)
        ledger.advance(by: 0.75)
        let cart = Self.piece(2, x: 0)
        let cartCut = ledger.update(moving: [gate, cart], settled: [])
        #expect(cartCut)
        ledger.advance(by: 0.5)
        let moved = [Self.piece(1, x: 10), Self.piece(2, x: 10)]
        let gateCut = ledger.update(moving: moved, settled: [])
        #expect(gateCut)
        #expect(ledger.moving == [moved[0], cart])
        ledger.advance(by: 0.5)
        let secondCartCut = ledger.update(moving: moved, settled: [])
        #expect(secondCartCut)
        #expect(ledger.moving == moved)
    }

    @Test func aPieceThatHardlyMovedIsNotCutAgain() {
        var ledger = NavigationObstacleLedger()
        let gate = Self.piece(1, x: 0)
        let firstCut = ledger.update(moving: [gate], settled: [])
        #expect(firstCut)
        ledger.advance(by: 5)
        let smallMoveCut = ledger.update(moving: [Self.piece(1, x: 4)], settled: [])
        #expect(!smallMoveCut)
        #expect(ledger.moving == [gate])
    }

    /// Coming to rest needs no second.
    @Test func aBodyThatComesToRestIsCutAtOnce() {
        var ledger = NavigationObstacleLedger()
        let firstCut = ledger.update(moving: [Self.piece(1, x: 0)], settled: [])
        #expect(firstCut)
        ledger.advance(by: 0.25)
        let resting = [Self.piece(1, x: 3)]
        let restingCut = ledger.update(moving: [], settled: resting)
        #expect(restingCut)
        #expect(ledger.moving.isEmpty)
        #expect(ledger.settled == resting)
        let repeatedCut = ledger.update(moving: [], settled: resting)
        #expect(!repeatedCut)
    }
}
