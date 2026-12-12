// The IMGS DNAM depth of field values through the image-space parameters.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyRenderCore
import Testing

struct ImageSpaceDepthOfFieldTests {
    private typealias Fixture = ESMFixture

    static func imageSpace(strength: Float, distance: Float, range: Float) throws -> ImageSpace {
        try ImageSpace(record: Fixture.record("IMGS", fields: [
            ("EDID", Fixture.zstring("Focus")),
            ("DNAM", Fixture.f32(strength, distance, range))
        ]))
    }

    @Test func theImageSpaceCarriesItsFocus() throws {
        let parameters = try ImageSpaceParameters(
            Self.imageSpace(strength: 0.5, distance: 1000, range: 2000)
        )
        #expect(parameters.depthOfField == SIMD3(0.5, 1000, 2000))
        #expect(parameters.isNeutral)
    }

    @Test func blendingWeighsTheFocus() throws {
        let near = try ImageSpaceParameters(Self.imageSpace(strength: 1, distance: 0, range: 0))
        let far = try ImageSpaceParameters(
            Self.imageSpace(strength: 0, distance: 4000, range: 400)
        )
        let blended = ImageSpaceParameters.blend([(near, 0.25), (far, 0.75)])
        #expect(blended.depthOfField == SIMD3(0.25, 3000, 300))
    }

    @Test func displayClampKeepsTheStrengthAShare() {
        var parameters = ImageSpaceParameters()
        parameters.depthOfField = SIMD3(3, -10, 500)
        #expect(parameters.clampedForDisplay.depthOfField == SIMD3(1, 0, 500))
    }

    static func coded(_ word: UInt16) throws -> ImageSpace {
        try ImageSpace(record: Fixture.record("IMGS", fields: [
            ("DNAM", Fixture.f32(1, 0, 2000) + Fixture.u16(0, word))
        ]))
    }

    @Test func theBlurCodeIsTheHighHalfOfAFloat() throws {
        let plain = try #require(Self.coded(16384).depthOfField)
        #expect(plain.blurCode == 0)
        #expect(plain.blurRadius == 0)
        #expect(plain.keepsSkySharp == false)
        let sharpSky = try #require(Self.coded(16736).depthOfField)
        #expect(sharpSky.blurCode == 3)
        #expect(sharpSky.blurRadius == 1)
        #expect(sharpSky.keepsSkySharp == true)
        let widest = try #require(Self.coded(17000).depthOfField)
        #expect(widest.blurRadius == 7)
        #expect(try Self.coded(0xFFFF).depthOfField?.blurCode == nil)
    }

    @Test func bit7OfTheCodeFocusesOnTheViewCentre() throws {
        // 130.0 is 0x43020000: bit 7 set, sides 2.
        #expect(try #require(Self.coded(0x4302).depthOfField).focusesOnViewCentre)
        #expect(try !#require(Self.coded(16736).depthOfField).focusesOnViewCentre)
        #expect(try ImageSpaceParameters(Self.coded(0x4302)).depthOfFieldFocusesCentre)
    }

    @Test func theCodeReachesTheParameters() throws {
        let parameters = try ImageSpaceParameters(Self.coded(16736))
        #expect(parameters.depthOfFieldBlurRadius == 1)
        #expect(parameters.depthOfFieldKeepsSkySharp)
        let uncoded = try ImageSpaceParameters(
            Self.imageSpace(strength: 1, distance: 0, range: 100)
        )
        #expect(uncoded.depthOfFieldBlurRadius == 3)
        #expect(!uncoded.depthOfFieldKeepsSkySharp)
    }

    @Test func modifierFlagsPickTheSides() {
        #expect(DepthOfFieldSides(flags: 0x01) == .front)
        #expect(DepthOfFieldSides(flags: 0x06) == .back)
        #expect(DepthOfFieldSides(flags: 0x03) == .neither)
        #expect(DepthOfFieldSides(flags: 0x04) == .both)
    }

    @Test func anImageSpaceBlursTheFarSide() throws {
        let parameters = try ImageSpaceParameters(
            Self.imageSpace(strength: 0.7, distance: 0, range: 10000)
        )
        #expect(parameters.depthOfFieldSides == .back)
        #expect(ImageSpaceParameters().depthOfFieldSides == .both)
    }

    @Test func theCodeBitsOrOverTheBlendWhateverTheWeight() throws {
        let sharpSky = try ImageSpaceParameters(Self.coded(16736))
        var front = ImageSpaceParameters()
        front.depthOfFieldSides = .front
        let blended = ImageSpaceParameters.blend([(front, 0.99), (sharpSky, 0.01)])
        #expect(blended.depthOfFieldKeepsSkySharp)
        // Front and back together blur nothing.
        #expect(blended.depthOfFieldSides == .neither)
    }
}
