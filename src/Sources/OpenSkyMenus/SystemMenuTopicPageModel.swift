// The Help and Installed Content pages of the system menu: a list of topics, and
// the text of the one the player opened. See
// docs/skyrim/ui/system-menu.md#help-and-installed-content.

import Foundation
import OpenSkyGameData
public import OpenSkyMenusInterface

/// Where the Help and Installed Content pages read their topics. The app answers
/// from the load order; without game data both lists are empty.
@MainActor
public protocol SystemMenuTopicSource: AnyObject {
    func systemMenuTopics(_ page: SystemMenuPage) -> [SystemMenuTopic]
}

nonisolated extension SystemMenuTopic {
    /// One topic per help message or Creation message, titled by its `FULL`, with its `DESC`
    /// as the text.
    public static func topics(_ messages: [BuiltMessage]) -> [SystemMenuTopic] {
        messages.compactMap { message in
            guard let title = message.title, !title.isEmpty else { return nil }
            return SystemMenuTopic(
                title: title, text: MenuBodyText.withoutCarriageReturns(message.text)
            )
        }
    }
}
