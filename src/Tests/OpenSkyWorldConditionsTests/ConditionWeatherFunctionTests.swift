// The weather condition functions over a sky built in code
// (docs/skyrim/scripting/condition-functions.md#weather).

@testable import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import Testing

struct ConditionWeatherFunctionTests {
    private static let rainID: UInt32 = 0x0600
    private static let rain = ConditionWeather(
        weather: FormID(rainID), classification: .rainy,
        precipitationBegin: 0.5, precipitationEnd: 0.25
    )
    private static let clear = ConditionWeather(
        weather: FormID(0x0601), classification: .pleasant
    )

    private static func value(
        _ function: UInt16, _ sky: WeatherConditionResolution, parameter1: UInt32 = 0,
        data: ConditionDataResolution = ConditionDataResolution()
    ) throws -> Float? {
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.weather = sky
        context.data = data
        var evaluator = ConditionEvaluator(context: context.using(.standard))
        // Every answer lies from 0 to 1, in steps this search can tell apart.
        for step in 0 ... 20 {
            let right = Float(step) / 20
            let outcome = try evaluator.evaluate(ConditionEvaluatorFixture.comparing(
                functionIndex: function, 0, right, parameter1: parameter1
            ))
            if outcome.isTrue { return right }
            if !outcome.isConclusive { return nil }
        }
        return -1
    }

    @Test func theShareSplitsBetweenTheTwoWeathers() throws {
        let sky = WeatherConditionResolution(
            incoming: Self.clear, outgoing: Self.rain, share: 0.75, windSpeed: 0.5
        )
        #expect(try Self.value(266, sky) == 0.75)
        #expect(try Self.value(267, sky) == 0)
        #expect(try Self.value(148, sky) == 0.75)
        #expect(try Self.value(147, sky) == 0.5)
        #expect(try Self.value(149, sky, parameter1: 0x0601) == 1)
        #expect(try Self.value(149, sky, parameter1: Self.rainID) == 0)
    }

    @Test(arguments: [(Float(0.5), Float(0)), (0.55, 1)])
    func rainStartsAfterItsFadeIn(share: Float, isRaining: Float) throws {
        let sky = WeatherConditionResolution(
            incoming: Self.rain, outgoing: Self.clear, share: share, windSpeed: 0
        )
        #expect(try Self.value(62, sky) == isRaining)
        #expect(try Self.value(75, sky) == 0)
    }

    @Test(arguments: [(Float(0.2), Float(1)), (0.25, 0)])
    func rainEndsWithItsFadeOut(share: Float, isRaining: Float) throws {
        let sky = WeatherConditionResolution(
            incoming: Self.clear, outgoing: Self.rain, share: share, windSpeed: 0
        )
        #expect(try Self.value(62, sky) == isRaining)
    }

    @Test func aSettledWeatherCountsWhole() throws {
        let sky = WeatherConditionResolution(incoming: Self.rain, windSpeed: 1)
        #expect(try Self.value(62, sky) == 1)
        #expect(try Self.value(148, sky) == 1)
        #expect(try Self.value(266, sky) == 0)
    }

    @Test func withoutASkyEachAnswerIs0AndTheWindIsUnknown() throws {
        let sky = WeatherConditionResolution(incoming: nil, windSpeed: nil)
        for function: UInt16 in [62, 75, 148, 149, 266, 267] {
            #expect(try Self.value(function, sky) == 0)
        }
        #expect(try Self.value(147, sky) == nil)
        #expect(try Self.value(62, .empty) == nil, "no world runs")
    }

    @Test func theCurrentWeatherMayBeInAFormList() throws {
        let plugin = try KeywordFixture.plugin(formLists: [
            FormListFixture.recordBytes(formID: 0x10, editorID: "Rains", entries: [Self.rainID])
        ])
        let data = ConditionDataResolution(
            formLists: FormListStore(plugins: [("Test.esm", plugin)]), sourcePlugin: "Test.esm"
        )
        let raining = WeatherConditionResolution(incoming: Self.rain, windSpeed: 0)
        let dry = WeatherConditionResolution(incoming: Self.clear, windSpeed: 0)
        #expect(try Self.value(149, raining, parameter1: 0x10, data: data) == 1)
        #expect(try Self.value(149, dry, parameter1: 0x10, data: data) == 0)
    }

    @Test func aRecordFillsTheFades() {
        let bare = ConditionWeather(FormID(1), record: nil)
        #expect(bare == ConditionWeather(weather: FormID(1), classification: .none))
    }
}
