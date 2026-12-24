// The arithmetic of the SWF layer's offscreen pictures: blur weights, pixel boxes, and the
// places in the shared texture.

@testable import OpenSkyRendering
import simd
import Testing

struct SWFLayerMathTests {
    /// The weight of every sample, both sides counted.
    private static func total(_ kernel: SWFBoxKernel) -> Float {
        kernel.half[0] + 2 * kernel.half.dropFirst().reduce(0, +)
    }

    @Test func onePassIsAPlainBox() {
        let kernel = SWFBoxKernel(width: 5, passes: 1)
        #expect(kernel.half.count == 3 && kernel.step == 1 && kernel.reach == 2)
        #expect(kernel.half.allSatisfy { abs($0 - 0.2) < 1e-6 })
    }

    /// A box of 2 pixels lies over the middle, so it takes half of each neighbour.
    @Test func aPartOfAPixelIsCutOff() {
        let kernel = SWFBoxKernel(width: 2.9, passes: 1)
        #expect(kernel == SWFBoxKernel(width: 2, passes: 1))
        #expect(kernel.half.count == 2)
        #expect(abs(kernel.half[0] - 0.5) < 1e-6 && abs(kernel.half[1] - 0.25) < 1e-6)
    }

    @Test func anEvenBoxHasHalfWeightsAtItsEnds() {
        let kernel = SWFBoxKernel(width: 4, passes: 1)
        #expect(kernel.half == [0.25, 0.25, 0.125])
    }

    @Test(arguments: [Float(0), 1, 1.9, -3, .nan])
    func aWidthOfOnePixelOrLessChangesNothing(width: Float) {
        let kernel = SWFBoxKernel(width: width, passes: 3)
        #expect(kernel.half == [1] && kernel.reach == 0)
    }

    /// Two passes of a box of 3 give the weights 1, 2, 3, 2, 1.
    @Test func morePassesFallOffSmoothly() {
        let kernel = SWFBoxKernel(width: 3, passes: 2)
        #expect(kernel.half.count == 3)
        #expect(abs(kernel.half[1] / kernel.half[0] - 2 / 3) < 1e-6)
        #expect(abs(kernel.half[2] / kernel.half[0] - 1 / 3) < 1e-6)
    }

    @Test func aWideBlurSpreadsItsSamples() {
        let kernel = SWFBoxKernel(width: 255, passes: 15)
        #expect(kernel.half.count <= SWFBoxKernel.limit + 1)
        #expect(kernel.step > 1 && kernel.reach > 255)
        #expect(abs(Self.total(kernel) - 1) < 1e-4)
        let falls = zip(kernel.half, kernel.half.dropFirst()).allSatisfy { $0 >= $1 }
        #expect(falls, "no step in the blur")
    }

    @Test func aBoxGrowsByItsMarginAndStaysNearTheView() throws {
        let box = try #require(SWFPixelBox.around([SIMD2(10.5, 20), SIMD2(5, 30.2)]))
        #expect(box == SWFPixelBox(low: SIMD2(5, 20), high: SIMD2(10.5, 30.2)))
        let view = SIMD2<Float>(100, 100)
        #expect(
            box.pixels(margin: 2, view: view)
                == SWFPixelBox(low: SIMD2(3, 18), high: SIMD2(13, 33))
        )
        let wide = SWFPixelBox(low: SIMD2(-500, -500), high: SIMD2(500, 500))
        #expect(
            wide.pixels(margin: 4, view: view)
                == SWFPixelBox(low: SIMD2(-4, -4), high: SIMD2(104, 104))
        )
        let outside = SWFPixelBox(low: SIMD2(200, 0), high: SIMD2(210, 10))
        #expect(outside.pixels(margin: 4, view: view) == nil)
        #expect(outside.union(nil) == outside)
        #expect(outside.union(box).low == SIMD2(5, 0))
        #expect(SWFPixelBox.around([]) == nil)
    }

    @Test func boxesFillRowsUntilTheTextureIsFull() {
        var packer = SWFLayerPacker(size: SIMD2(100, 60))
        #expect(packer.place(SIMD2(60, 20)) == SIMD2(0, 0))
        #expect(packer.place(SIMD2(40, 30)) == SIMD2(60, 0))
        #expect(packer.place(SIMD2(50, 30)) == SIMD2(0, 30))
        #expect(!packer.isFull)
        #expect(packer.place(SIMD2(60, 10)) == nil)
        #expect(packer.isFull)
    }
}
