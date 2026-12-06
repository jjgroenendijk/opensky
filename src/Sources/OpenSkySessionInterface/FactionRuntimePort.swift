public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM

/// What the world adapters use of `FactionRuntime`.
public protocol FactionRuntimePort {
    var derivation: HostilityDerivation { get }
    /// `key`'s rank in `faction`, or nil when it is no member.
    func rank(of key: ReferenceKey, in faction: ReferenceKey) -> Int8?
}
