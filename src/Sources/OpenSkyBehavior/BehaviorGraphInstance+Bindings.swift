// How a running graph reads a binding's character property and an enable binding, and the
// bound value lookups its nodes use (docs/skyrim/animation/behavior-runtime.md#bindings).

import Foundation
import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance {
    /// The name of the character property a type 1 binding reads, from the graph's list.
    func characterProperty(_ binding: HKBVariableBinding) -> String? {
        let index = binding.variableIndex
        guard characterPropertyNames.indices.contains(index) else { return nil }
        return characterPropertyNames[index]
    }

    /// True when `node`'s binding set names a binding that disables it.
    public func isDisabled(_ node: BehaviorCompiledNode) -> Bool {
        guard let compiled = node.bindings, let index = compiled.enableIndex else { return false }
        // The game skips a bit-addressed binding on a member that is not an integer, and
        // `m_enable` is a bool (docs/skyrim/animation/behavior-runtime.md#bindings).
        guard compiled.bindings[index].bitIndex < 0 else {
            tally.note(.bitBindingOnBool)
            return false
        }
        guard let value = resolve(compiled.bindings[index]) else { return false }
        return !value.boolValue
    }
}

nonisolated extension [String: BehaviorVariableValue] {
    /// The bound float for `path`, or `fallback` when nothing is bound there.
    /// `path` may be spelled with or without the Havok `m_` prefix.
    func float(_ path: String, or fallback: Float) -> Float {
        value(path)?.realValue ?? fallback
    }

    /// The bound integer for `path`, or `fallback`.
    func int(_ path: String, or fallback: Int) -> Int {
        value(path)?.intValue ?? fallback
    }

    private func value(_ path: String) -> BehaviorVariableValue? {
        self[BehaviorCompiledBindings.normalizedMemberPath(path)]
    }
}
