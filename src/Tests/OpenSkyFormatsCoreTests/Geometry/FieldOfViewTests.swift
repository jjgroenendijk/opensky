// The field of view number is the horizontal angle of a 16:9 window
// (docs/skyrim/camera/field-of-view.md).

import OpenSkyFormatsCore
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct FieldOfViewTests {
    private static let degree: Float = .pi / 180

    @Test(arguments: [(number: Float(80), vertical: Float(50.53)), (50, 29.40), (97.11, 65)])
    func theNumberGivesTheVerticalAngleAndBack(number: Float, vertical: Float) {
        let angle = FieldOfView.vertical(number: number)
        #expect(abs(angle / Self.degree - vertical) < 0.02)
        #expect(abs(FieldOfView.number(vertical: angle) - number) < 0.001)
    }

    @Test func aClipAddsToTheNumber() {
        let view = FieldOfView.vertical(number: 80)
        let zoomed = FieldOfView.adding(degrees: -30, toVertical: view)
        #expect(abs(zoomed - FieldOfView.vertical(number: 50)) < 1e-5)
        #expect(abs(FieldOfView.factor(vertical: zoomed) - 0.625) < 1e-4)
        #expect(FieldOfView.adding(degrees: 0, toVertical: view) == view)
        #expect(FieldOfView.adding(degrees: .nan, toVertical: view) == view)
        let widest = FieldOfView.adding(degrees: 500, toVertical: view)
        #expect(abs(FieldOfView.number(vertical: widest) - 160) < 0.01)
    }
}
