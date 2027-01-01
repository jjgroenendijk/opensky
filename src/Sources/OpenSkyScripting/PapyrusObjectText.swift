// The text of an object in the script log and in a string
// (docs/skyrim/scripting/papyrus-log.md#the-text-of-an-object).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface

/// What the world knows about the objects that the log names.
struct PapyrusObjectTextSources {
    /// Who holds the inventory item whose script goes by a key. Nil for any other object.
    var itemHolder: (ReferenceKey) -> ReferenceKey? = { _ in nil }
    /// Whether the reference has been deleted.
    var isGone: (ReferenceKey) -> Bool = { _ in false }
    /// Known from the session's start, before the first cell attaches.
    var formIDResolver: () -> FormIDResolver? = { nil }
}

extension PapyrusWorldRuntime {
    /// Writes what stands between `<` and `>` in the text of an object.
    struct ObjectText {
        /// Each name is cut here.
        static let nameLimit = 79

        let world: PapyrusWorldRuntime

        func text(of handle: PapyrusObjectHandle) -> String {
            if let slot = world.questRuns.aliasSlot(for: handle) {
                return aliasText(slot)
            }
            guard let key = world.referenceKey(for: handle) else {
                return unsafe String(format: "Unknown handle (%016llX)", handle.rawValue)
            }
            let instance = world.keysByHandle[handle]
            if let run = instance?.effectRun {
                return "Active effect \(run) on "
                    + (isGone(key) ? "<nullptr actor>" : "") + id(of: key)
            }
            if let instance, world.dialogueInstanceKeys.contains(instance) {
                return lineText(key)
            }
            if case let .generated(number) = key, let holder = world.objectTexts.itemHolder(key) {
                return "Item \(number) in "
                    + (isGone(holder) ? "<nullptr container>" : "container ") + id(of: holder)
            }
            return (isGone(key) ? "<nullptr form>" : "") + id(of: key)
        }

        private func aliasText(_ slot: PapyrusAliasSlot) -> String {
            let names = world.aliasResolution.names(alias: slot.aliasID, questKey: slot.quest)
            guard let alias = names.alias, let quest = names.quest else {
                return "<nullptr alias> (\(slot.aliasID)) on <nullptr quest>" + id(of: slot.quest)
            }
            return "alias \(cut(alias)) on quest \(cut(quest))" + id(of: slot.quest)
        }

        private func lineText(_ line: ReferenceKey) -> String {
            let start = "topic info \(digits(of: line) ?? "") on "
            guard let quest = world.fragmentQuests[line] else { return start + "<nullptr quest>" }
            return start + "quest " + cut(world.aliasResolution.questName(quest) ?? "")
                + id(of: quest)
        }

        /// ` (0001A696)`. The editor ID before it is left out, because the game rarely keeps it.
        private func id(of key: ReferenceKey) -> String {
            digits(of: key).map { " (\($0))" } ?? ""
        }

        private func digits(of key: ReferenceKey) -> String? {
            let formID: UInt32
            switch key {
            case .player:
                formID = 0x14
            case let .plugin(name, objectID):
                let resolved = ResolvedFormID(plugin: name, objectID: objectID)
                let resolver = world.objectTexts.formIDResolver() ?? world.formIDResolver
                guard let local = resolver?.localFormID(of: resolved) else {
                    return nil
                }
                formID = local.rawValue
            case let .generated(sequence):
                formID = 0xFF00_0000 | UInt32(truncatingIfNeeded: sequence & 0xFFFFFF)
            }
            return unsafe String(format: "%08X", formID)
        }

        /// The game frees only a reference that was made in play.
        private func isGone(_ key: ReferenceKey) -> Bool {
            guard key != .player, case .generated = key else { return false }
            return world.objectTexts.isGone(key)
        }

        private func cut(_ name: String) -> String {
            String(name.prefix(Self.nameLimit))
        }
    }
}
