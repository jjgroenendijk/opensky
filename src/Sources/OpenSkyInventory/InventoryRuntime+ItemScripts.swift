// Which copies of a scripted item get script instances of their own
// (docs/skyrim/scripting/script-lifetime.md#when-the-instance-is-made).

public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
import OpenSkyWorldState

/// Says whether an item's record has scripts. A class, because every copy of one
/// `InventoryRuntime` shares it.
public final class ScriptedItems {
    public var isScripted: (FormID) -> Bool = { _ in false }
}

extension InventoryRuntime {
    /// The `count` units of `item` that one `AddItem` makes. One unit gets instances, or the
    /// whole stack shares them when its units have an owner or a condition.
    func scripted(_ copies: [ItemCopy], of item: FormID, count: Int32) -> [ItemCopy] {
        guard count > 0, scriptedItems.isScripted(item) else { return copies }
        let key = store.allocateGeneratedKey()
        let isShared = copies.contains { !$0.isPlain }
        var units = copies
        units += Array(repeating: .plain, count: max(0, Int(count) - copies.count))
        for index in units.indices where isShared || index == 0 {
            units[index].script = key
        }
        return units
    }

    /// Gives instances to the units of `holder` without any. It counts the units of the
    /// holder's record first and the units added in play second, so some units can stay plain.
    public func addScriptsToItems(of holder: InventoryHolder) {
        let inventory = inventory(of: holder)
        let scripted = Set(inventory.stacks.map(\.item)).filter(scriptedItems.isScripted)
        guard !scripted.isEmpty else { return }
        let record = baseline(of: holder)
        let before = itemCopies(of: holder)
        var state = before
        for item in scripted.sorted(by: { $0.rawValue < $1.rawValue }) {
            let held = inventory.count(of: item)
            let own = min(record.count(of: item), held)
            let known = Int32(state.scripts(of: item, held: held).count)
            let first = max(0, own - known)
            let second = max(0, held - own - known - first)
            let keys = (0 ..< first + second).map { _ in store.allocateGeneratedKey() }
            state = state.addingScripts(keys, to: item, held: held)
        }
        if state != before {
            writeCopies(state, for: holder)
        }
    }
}
