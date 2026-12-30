// What the Script adapter parts remember between calls. The owner keeps one and hands it to
// each part that needs it, so no part holds the owner.

public import OpenSkyAIPackages
public import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyScripting
public import OpenSkyWeather

public final class ScriptPartState {
    /// Each model's node origins in model space, keyed by lowercased node name.
    public var modelNodes: AssetLoader<String, [String: PosedBone]>?
    /// The sphere around each model, for a script's sight check. Nil inside for a model
    /// without a shape.
    var modelBalls: AssetLoader<String, BoundingSphere?>?
    /// Node lookups that wait for their model to load.
    public var nodeWaits: [ModelNodeWait] = []
    public var nextNodeToken = ModelNodeWait.firstToken
    /// `Sound.PlayAndWait` answers the scheduler has not taken yet.
    var soundWaitAnswers: [UInt64: Bool] = [:]
    public var pathWaits = ScriptPathWaits()
    /// `PathToReference` answers the scheduler has not taken yet.
    var pathWaitAnswers: [UInt64: Bool] = [:]
    /// The bodies a `Reset` fades out, and the new ones that fade in.
    public var bodyFades = BodyFades()
    /// The objects that `Enable` and `Disable` fade.
    public var objectFades = ObjectFades()
    /// The resets a loaded save waits for, with the share of the fade that is over. They go
    /// on in the first update, when the cells are there.
    var waitingResets: [ReferenceKey: Float] = [:]
    /// The session's weather. The composition root sets it, so the host stays port-only.
    public var weather: () -> WeatherSystem? = { nil }
    /// The bridge `makeBridge` built; the script port shows it only as a port.
    weak var bridge: PapyrusWorldStateBridge?

    public init() {}
}
