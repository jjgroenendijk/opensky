// Weather condition functions. They read the weather the sky moves toward, the one it
// leaves, and the share between them, which the world fills from the weather runtime.
// See docs/skyrim/scripting/condition-functions.md#weather.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData

/// One weather of the sky, as the condition functions read it.
nonisolated public struct ConditionWeather: Equatable, Sendable {
    /// Load-order FormID.
    let weather: FormID
    let classification: Weather.Precipitation
    /// The transition shares at which its rain or snow starts and ends, 0 to 1.
    let precipitationBegin: Float
    let precipitationEnd: Float

    public init(
        weather: FormID, classification: Weather.Precipitation,
        precipitationBegin: Float = 0, precipitationEnd: Float = 1
    ) {
        self.weather = weather
        self.classification = classification
        self.precipitationBegin = precipitationBegin
        self.precipitationEnd = precipitationEnd
    }

    /// A weather and its record, when the load order has one.
    public init(_ weather: FormID, record: Weather?) {
        self.init(
            weather: weather, classification: record?.data?.precipitation ?? .none,
            precipitationBegin: record?.data?.precipitationBeginFadeIn ?? 0,
            precipitationEnd: record?.data?.precipitationEndFadeOut ?? 1
        )
    }
}

/// The sky's weathers. In an interior with no sky they stay those of the last outdoor sky.
nonisolated public struct WeatherConditionResolution: ConditionResolution, Sendable {
    public static let empty = WeatherConditionResolution(isAvailable: false)

    /// False without a running world, which can answer nothing.
    let isAvailable: Bool
    /// The incoming, or settled, weather. Nil before the first pick.
    let incoming: ConditionWeather?
    /// The weather a running transition leaves.
    let outgoing: ConditionWeather?
    /// How far the transition is, 0 to 1; 1 when nothing changes, 0 before the first pick.
    let share: Float
    /// 0 to 1. Nil when there is no sky.
    let windSpeed: Float?

    private init(isAvailable: Bool) {
        self.isAvailable = isAvailable
        incoming = nil
        outgoing = nil
        share = 0
        windSpeed = nil
    }

    public init(
        incoming: ConditionWeather?, outgoing: ConditionWeather? = nil, share: Float = 1,
        windSpeed: Float?
    ) {
        isAvailable = true
        self.incoming = incoming
        self.outgoing = outgoing
        self.share = incoming == nil ? 0 : outgoing == nil ? 1 : share
        self.windSpeed = windSpeed
    }

    /// The share of the sky, 0 to 1, that has `classification`.
    func share(of classification: Weather.Precipitation) -> Float {
        (incoming?.classification == classification ? share : 0)
            + (outgoing?.classification == classification ? 1 - share : 0)
    }

    /// Whether `kind`, rain or snow, falls now by the two weathers' fade values.
    func falls(_ kind: Weather.Precipitation) -> Bool {
        if let incoming, incoming.classification == kind, share > incoming.precipitationBegin {
            return true
        }
        guard let outgoing, outgoing.classification == kind else { return false }
        return share < outgoing.precipitationEnd
    }
}

nonisolated extension ConditionContext {
    public var weather: WeatherConditionResolution {
        _read { yield self[resolution: WeatherConditionResolution.self] }
        set { self[resolution: WeatherConditionResolution.self] = newValue }
    }
}

nonisolated extension ConditionFunctions {
    nonisolated public enum ConditionFunctionsWeather {
        public static func installWeather(_ registry: inout ConditionFunctionRegistry) {
            // "this will return true as soon as the weather starts transitioning into the
            // specified weather" (<https://ck.uesp.net/wiki/GetIsCurrentWeather>).
            registry.register(ConditionFunction(
                index: 149, name: "GetIsCurrentWeather", parameter1: .formID
            ) { call in
                guard let parameter = call.parameter1 else {
                    return .failure(.unresolvedParameter(149))
                }
                return Self.sky(call).map { sky in
                    guard let weather = sky.incoming?.weather else { return 0 }
                    return ConditionFunctions.isTrue(
                        weather == parameter.asFormID || Self.list(parameter, holds: weather, call)
                    )
                }
            })
            registerShare(266, "IsPleasant", of: .pleasant, &registry)
            registerShare(267, "IsCloudy", of: .cloudy, &registry)
            registerFall(62, "IsRaining", of: .rainy, &registry)
            registerFall(75, "IsSnowing", of: .snow, &registry)
            registry.register(ConditionFunction(
                index: 148, name: "GetCurrentWeatherPercent"
            ) { call in
                Self.sky(call).map(\.share)
            })
            registry.register(ConditionFunction(index: 147, name: "GetWindSpeed") { call in
                call.context.weather.windSpeed.map { .success($0) }
                    ?? .failure(.unavailableData(.weather))
            })
        }

        private static func registerShare(
            _ index: UInt16, _ name: String, of classification: Weather.Precipitation,
            _ registry: inout ConditionFunctionRegistry
        ) {
            registry.register(ConditionFunction(index: index, name: name) { call in
                Self.sky(call).map { $0.share(of: classification) }
            })
        }

        private static func registerFall(
            _ index: UInt16, _ name: String, of kind: Weather.Precipitation,
            _ registry: inout ConditionFunctionRegistry
        ) {
            registry.register(ConditionFunction(index: index, name: name) { call in
                Self.sky(call).map { ConditionFunctions.isTrue($0.falls(kind)) }
            })
        }

        /// Whether `parameter` names a form list with `weather` in it.
        private static func list(
            _ parameter: Condition.Parameter, holds weather: FormID, _ call: ConditionCall
        ) -> Bool {
            guard
                let lists = call.context.data.formLists,
                let plugin = call.context.data.sourcePlugin,
                let list = lists.resolvedID(parameter.asFormID, fromPlugin: plugin),
                let member = lists.resolvedID(
                    weather, fromPlugin: FormIDResolver.loadOrderSpaceName
                )
            else { return false }
            return lists.contains(member, in: list)
        }

        private static func sky(
            _ call: ConditionCall
        ) -> Result<WeatherConditionResolution, ConditionFailure> {
            let sky = call.context.weather
            guard sky.isAvailable else { return .failure(.unavailableData(.weather)) }
            return .success(sky)
        }
    }
}
