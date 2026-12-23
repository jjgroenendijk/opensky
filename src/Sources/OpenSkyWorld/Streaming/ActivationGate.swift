// The check every use-key activation passes before it publishes. The lock runtime
// answers it; a refused press raises a refusal event and nothing else.
// See docs/skyrim/world/locks.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface

@MainActor
public final class ActivationGateSeam {
    /// One check per step, asked in step order. The first refusal wins.
    private var checks: [(
        step: ActivationGateStep,
        check: (InteractionTarget, _ defaultProcessingOnly: Bool) -> ActivationRefusal?
    )] = []
    /// Whether a perk's Filter Activation refuses the reference, so the pick passes over it.
    public var isFiltered: ((FormID) -> Bool)?
    /// Asked after the gate lets a press through. True means the player's perk
    /// choices took the press over, so the target's own action does not run.
    public var perkChoices: ((InteractionTarget) -> Bool)?
    /// Fires for each refused press. The HUD, audio, and the lockpicking menu listen.
    public let refusals = FrameSchedule<ActivationRefusalStep, ActivationRefusalEvent>()

    /// A use-key press that activated nothing: its target refused, or, with nil, it had none.
    public var onFailedPress: ((ActivationRefusalEvent?) -> Void)?

    public init() {}

    public func register(
        _ step: ActivationGateStep,
        _ check: @escaping (InteractionTarget) -> ActivationRefusal?
    ) {
        insert(step) { target, _ in check(target) }
    }

    /// The `activation` step. Its check also hears whether a script asked for the target's
    /// own action only, which skips a blocked activation.
    public func registerActivation(
        _ check: @escaping (InteractionTarget, _ defaultProcessingOnly: Bool) -> ActivationRefusal?
    ) {
        insert(.activation, check)
    }

    /// A second check in one step is a wiring bug and traps.
    private func insert(
        _ step: ActivationGateStep,
        _ check: @escaping (InteractionTarget, Bool) -> ActivationRefusal?
    ) {
        precondition(!checks.contains { $0.step == step }, "gate step \(step) registered twice")
        let index = checks.firstIndex { $0.step.rawValue > step.rawValue } ?? checks.count
        checks.insert((step, check), at: index)
    }

    /// The first refusal in step order, or nil to let the press through.
    public func refusal(
        for target: InteractionTarget, defaultProcessingOnly: Bool = false
    ) -> ActivationRefusal? {
        for entry in checks {
            if let refusal = entry.check(target, defaultProcessingOnly) {
                return refusal
            }
        }
        return nil
    }
}
