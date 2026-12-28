// The witness seam: which observers have fully detected a target. Crime asks it
// who saw an act, without depending on the perception runtime.

public import OpenSkyFormatsESM

@MainActor
public protocol DetectionObserving: AnyObject {
    /// Every observer whose detection value of `target` is above 0, without stealth
    /// points: who saw a crime.
    func observersWitnessing(_ target: ReferenceKey) -> [ReferenceKey]

    /// The highest detection value any observer has of `target`; nil without an observer.
    func highestDetection(of target: ReferenceKey) -> Float?
}
