// What the idle runtime needs from a running sandbox: the area it takes markers in.

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

extension PackageCoordinator {
    /// The cylinder round the sandbox's place, with `fSandboxCylinderBottom` and
    /// `fSandboxCylinderTop` as its height. Nil when the actor runs no sandbox.
    public func sandboxArea(of actor: ReferenceKey) -> IdleSearchArea? {
        guard let machine = executions[actor]?.sandboxMachine else { return nil }
        return machine.idleArea(defaults: settings.sandbox)
    }

    /// The place of the actor's running sandbox, where it looks for someone to talk to.
    /// Nil when the actor runs no sandbox.
    public func sandboxPlace(of actor: ReferenceKey) -> PackagePlace? {
        executions[actor]?.sandboxMachine.map {
            PackagePlace(
                point: $0.center, radius: Int32($0.radius), reference: $0.placeReference
            )
        }
    }

    /// A sandbox with Allow Conversation sets, once when it starts, the running package's
    /// random conversation flag, 0x02
    /// (docs/skyrim/dialogue/random-conversations.md#package-interrupt-flags).
    public func allowsSandboxConversation(_ actor: ReferenceKey) -> Bool {
        SandboxRules(host: self).allowsSandboxConversation(actor)
    }
}

extension PackageCoordinator {
    /// The package of each sandboxing actor that the game placed since the last frame. One
    /// whose tree starts now picks from a new list anyway.
    func takePlacedSandboxes() -> [ReferenceKey: FormID] {
        defer { offscreen.placed = [] }
        return offscreen.placed.reduce(into: [:]) { result, actor in
            if let execution = executions[actor], execution.sandboxMachine != nil {
                result[actor] = execution.package
            }
        }
    }

    /// An actor the game placed picks its activity again when it keeps its package.
    func pickAgain(_ placed: [ReferenceKey: FormID]) {
        for actor in placed.keys.sorted() {
            guard
                let runner = executions[actor]?.runner,
                executions[actor]?.package == placed[actor]
            else { continue }
            for leaf in runner.runningNodes where runner.running[leaf]?.machine.isSandbox == true {
                step(actor, with: .placedByGame, leaf: leaf)
            }
        }
    }

    /// The player waits or rests, which stops the idle of every standing eater.
    func stopStandingMeals() {
        for actor in executions.keys.sorted() {
            guard
                let machine = executions[actor]?.sandboxMachine,
                machine.state == .sandboxing(.eatStanding), machine.sandbox.seat == nil
            else { continue }
            world?.packageSandboxActivityEnded(.eatStanding, actor: actor)
        }
    }

    /// Decides when a sandboxing actor may talk.
    struct SandboxRules {
        let host: PackageCoordinator

        func allowsSandboxConversation(_ actor: ReferenceKey) -> Bool {
            host.executions[actor]?.runner.allowsConversation ?? false
        }
    }
}

extension PackageWorld {
    public func packageActorIsSeated(_ actor: ReferenceKey) -> Bool {
        packageActorSeat(actor) != nil
    }

    public func packageActorEats(_: ReferenceKey) -> SandboxMealIdle {
        .plays
    }

    public func packageSandboxActivityEnded(_: SandboxActivity, actor _: ReferenceKey) {}
}
