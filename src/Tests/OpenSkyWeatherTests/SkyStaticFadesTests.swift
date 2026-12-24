// The alpha a sky static keeps through a weather transition.

import OpenSkyFormatsESM
import OpenSkyWeather
import Testing

struct SkyStaticFadesTests {
    private static let cloudy = FormID(0x100)
    private static let clear = FormID(0x200)
    private static let references: [UInt32: FormID] = [0xA: FormID(0x900)]

    /// Runs the steps in order and returns what each one takes away.
    private static func gone(_ steps: [Step]) -> [[UInt32: Float]] {
        var fades = SkyStaticFades()
        return steps.map { step in
            fades.update(
                references: step.references, weather: step.weather, outgoing: step.outgoing
            ) { _ in step.fade }
        }
    }

    private struct Step {
        let weather: FormID
        var outgoing: FormID?
        let fade: Float
        var references = SkyStaticFadesTests.references
    }

    @Test func aWeatherSetDirectlyGivesTheExactValue() {
        #expect(Self.gone([
            Step(weather: Self.clear, fade: 0), Step(weather: Self.cloudy, fade: 1)
        ]) == [[0xA: 1], [:]])
    }

    /// The last step starts the next transition at a fade of 1, which writes nothing.
    @Test func theLastAlphaOfATransitionStays() {
        #expect(Self.gone([
            Step(weather: Self.clear, fade: 0),
            Step(weather: Self.cloudy, outgoing: Self.clear, fade: 0.75),
            Step(weather: Self.cloudy, fade: 1),
            Step(weather: Self.clear, outgoing: Self.cloudy, fade: 1)
        ]) == [[0xA: 1], [0xA: 0.25], [0xA: 0.25], [0xA: 0.25]])
    }

    @Test func aFadeUnderTheLimitHides() {
        #expect(Self.gone([
            Step(weather: Self.cloudy, fade: 1),
            Step(weather: Self.clear, outgoing: Self.cloudy, fade: 0.009),
            Step(weather: Self.clear, fade: 0)
        ]) == [[:], [0xA: 1], [0xA: 1]])
    }

    @Test func aReferenceLoadedLaterGetsTheExactValue() {
        let both = Self.references.merging([0xB: FormID(0x900)]) { first, _ in first }
        #expect(Self.gone([
            Step(weather: Self.clear, fade: 0),
            Step(weather: Self.cloudy, outgoing: Self.clear, fade: 0.75),
            Step(weather: Self.cloudy, fade: 1, references: both),
            Step(weather: Self.cloudy, fade: 1, references: [:]),
            Step(weather: Self.cloudy, fade: 1)
        ]) == [[0xA: 1], [0xA: 0.25], [0xA: 0.25], [:], [:]])
    }
}
