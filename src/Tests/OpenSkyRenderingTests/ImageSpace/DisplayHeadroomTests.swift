// The HDR display option: the headroom it uses and the lift of a pixel past white
// (docs/opensky/rendering/image-space.md#hdr-display).

@testable import OpenSkyRendering
import Testing

@Suite("Display headroom")
struct DisplayHeadroomTests {
    @Test func offOrNoHeadroomKeepsWhite() {
        #expect(DisplayHeadroomState.headroom(enabled: false, screen: 4) == 1)
        #expect(DisplayHeadroomState.headroom(enabled: true, screen: 1) == 1)
        #expect(DisplayHeadroomState.headroom(enabled: true, screen: .nan) == 1)
        #expect(DisplayHeadroomState.headroom(enabled: true, screen: 4) == 4)
    }

    @Test func onlyPixelsPastWhiteLift() {
        #expect(DisplayHeadroomState.lift(luminance: 0.8, headroom: 4) == 1)
        #expect(DisplayHeadroomState.lift(luminance: 1, headroom: 4) == 1)
        // One unit past white lifts half the way: 1 + 3 * 1 / 2.
        #expect(DisplayHeadroomState.lift(luminance: 2, headroom: 4) == 2.5)
        #expect(DisplayHeadroomState.lift(luminance: 1000, headroom: 4) < 4)
        #expect(DisplayHeadroomState.lift(luminance: 1000, headroom: 4) > 3.99)
        #expect(DisplayHeadroomState.lift(luminance: 50, headroom: 1) == 1)
    }
}
