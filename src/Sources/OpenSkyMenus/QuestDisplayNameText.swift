// The text of an alias display name (docs/skyrim/ui/journal.md#display-names).

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyMenusInterface

nonisolated extension QuestAliasNaming {
    /// The `MESG` text, or `baseName` without one, with `<BaseName>` and the quest's tags
    /// replaced.
    public func displayText(message: String?, baseName: String, in quest: Quest) -> String {
        let text = (message ?? baseName).replacingOccurrences(
            of: "<BaseName>", with: baseName, options: .caseInsensitive
        )
        return substituting(text, in: quest)
    }
}
