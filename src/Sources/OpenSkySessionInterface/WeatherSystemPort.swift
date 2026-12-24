public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyRenderCore
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What the world adapters use of `WeatherSystem`.
public protocol WeatherSystemPort: AnyObject {
    var currentWeatherID: FormID? { get }
    /// The weather an unfinished transition moves away from; nil when settled.
    var outgoingWeatherID: FormID? { get }
    /// 0 to 1 through the running transition; 1 when settled.
    var transitionFraction: Float { get }
    /// The wind of the sky now, 0 to 1.
    var windSpeed: Float { get }
    func forceWeather(_ weather: FormID?, transition: WeatherTransition)
    var forced: FormID? { get }
    func resumeAutomatic()
    /// The weather for a saved game; nil when there is none.
    func savedWeather() -> SavedWeather<FormID>?
    func loadWeather(_ saved: SavedWeather<FormID>)
    /// Whether `hour` lies from the weather's sunrise begin to its sunset end.
    func isSunHours(hour: Float) -> Bool
    func setGlobalResolution(_ resolution: GlobalResolution?, reroll shouldReroll: Bool)
    var store: WeatherStore { get }
    func timeOfDayWeights(hour: Float) -> TimeOfDayWeights

    var blendedWeathers: [(weather: FormID, weight: Float)] { get }
    var currentWeatherEditorID: String? { get }
}

/// The default arguments a protocol requirement cannot carry.
extension WeatherSystemPort {}
