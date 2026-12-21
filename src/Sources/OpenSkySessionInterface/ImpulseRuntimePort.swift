public import OpenSkyCombatInterface
public import OpenSkyFormatsESM

/// What the world adapters use of `ImpulseRuntime`.
public protocol ImpulseRuntimePort: AnyObject {
    func advance(deltaTime: Float)
    func markThrownByPlayer(_ body: ReferenceKey)
    var settings: ImpulseSettings { get }
    var water: WaterImpactSettings { get }

    var events: [ImpulseEvent] { get }
    var splashCount: Int { get }
}

/// The default arguments a protocol requirement cannot carry.
extension ImpulseRuntimePort {}
