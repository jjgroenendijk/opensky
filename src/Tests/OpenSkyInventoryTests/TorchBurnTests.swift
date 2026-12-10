// A carried light burns down in the player's hand from its full time, starts again when
// equipped again, and a negative time never runs out.

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import Testing

struct TorchBurnTests {
    private static let torch = FormID(0x1D4EC)

    @Test func aTorchBurnsOutAfterItsTime() {
        var burn = TorchBurn()
        for _ in 0 ..< 239 {
            let step = burn.advance(held: (Self.torch, 240), delta: 1)
            #expect(step == .none)
        }
        #expect(burn.secondsLeft == 1)
        let last = burn.advance(held: (Self.torch, 240), delta: 1)
        #expect(last == .burnedOut(Self.torch))
        #expect(burn.item == nil)
    }

    /// 100 s, then put away, then equipped again: another full 240 s.
    @Test func equippingAgainStartsFromTheFullTime() {
        var burn = TorchBurn()
        _ = burn.advance(held: (Self.torch, 240), delta: 100)
        #expect(burn.secondsLeft == 140)
        _ = burn.advance(held: nil, delta: 1)
        _ = burn.advance(held: (Self.torch, 240), delta: 1)
        #expect(burn.secondsLeft == 239)
    }

    /// The torch burns on under water and starts full when the swim ends.
    @Test func theEndOfASwimRefillsTheTorch() {
        var burn = TorchBurn()
        _ = burn.advance(held: (Self.torch, 240), delta: 100)
        _ = burn.advance(held: (Self.torch, 240), delta: 30, handsOff: true)
        #expect(burn.secondsLeft == 110)
        _ = burn.advance(held: (Self.torch, 240), delta: 1)
        #expect(burn.secondsLeft == 239)
    }

    @Test func aRefillStartsFromTheFullTime() {
        var burn = TorchBurn()
        _ = burn.advance(held: (Self.torch, 240), delta: 100)
        burn.refill()
        _ = burn.advance(held: (Self.torch, 240), delta: 1)
        #expect(burn.secondsLeft == 239)
    }

    @Test func aNegativeTimeNeverRunsOut() {
        var burn = TorchBurn()
        for _ in 0 ..< 10 {
            let step = burn.advance(held: (Self.torch, -1), delta: 1000)
            #expect(step == .none)
        }
    }
}
