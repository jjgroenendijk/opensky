// The world-state side of the fades of `Enable` and `Disable`: what is written when a fade
// starts and ends (docs/skyrim/scripting/papyrus-activation.md#enable-and-disable).

public import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge {
    /// Set while `Disable(true)` fades an object, so that a save can go on with it.
    private static let disableWaits = "disableFade"

    /// Enables an object at the start of its fade, and keeps a fading-out one enabled.
    func startFade(of key: ReferenceKey, fadesIn: Bool, call: UInt64?) {
        if fadesIn, referenceState(for: key)?.enableState.isEnabled != true {
            write(ReferenceEnableState.enabled.erased, for: key)
        }
        worldState.set(ReferenceFadeState(), for: key, in: cellLocation(of: key))
        markDisable(of: key, fadesIn ? nil : true)
        if let call {
            world?.fadeWaits.insert(call)
        }
        natives.objectFade.start?(key, fadesIn, call)
    }

    func cancelFade(of key: ReferenceKey) {
        natives.objectFade.cancel?(key)
        clearFade(of: key)
    }

    /// The end of a fade. A faded-out object is disabled only now.
    public func finishFade(of key: ReferenceKey, isShown: Bool) {
        clearFade(of: key)
        if !isShown {
            write(ReferenceEnableState.disabled.erased, for: key)
        }
    }

    public func finishFadeWait(_ call: UInt64) {
        world?.fadeWaits.remove(call)
        world?.scheduler.answer(call, returning: .none)
    }

    /// Drops the fades of the session, and goes on with those of the save that was loaded.
    func resumeFades() {
        let waiting = worldState.sortedDirtyKeys().filter {
            scriptedState(of: $0).flag(Self.disableWaits) == true
        }
        natives.objectFade.replace?(waiting)
    }

    private func clearFade(of key: ReferenceKey) {
        worldState.reset(.fade, for: key)
        markDisable(of: key, nil)
    }

    private func markDisable(of key: ReferenceKey, _ flag: Bool?) {
        guard scriptedState(of: key).flag(Self.disableWaits) != flag else { return }
        updateScriptedState(of: key) { $0.setFlag(Self.disableWaits, flag) }
    }
}
