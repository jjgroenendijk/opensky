// Builds a `DialogueMenuModel` out of live dialogue state. A topic row shows
// the winning INFO's RNAM (`prompt`) when present, else the parent DIAL's FULL
// (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/INFO>). A spoken line
// is the INFO's TRDT text from `.ilstrings`. The tables were measured with
// `openskycli menu dialogue --text` (docs/skyrim/ui/dialogue-menu.md).

import Foundation
public import OpenSkyDialogueInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated extension DialogueMenuModel {
    /// What one topic row reads: the prompt of the winning response, else the name of the
    /// topic, else "Empty" (docs/skyrim/ui/dialogue-menu.md#text).
    public static func rowText(
        topic: DialogueTopic,
        info: TopicInfo?,
        strings: LocalizedStrings?,
        tags: DialogueTextTags = .none
    ) -> String {
        let prompt = text(info?.prompt, kind: .strings, strings: strings) ?? ""
        let name = text(topic.name, kind: .strings, strings: strings) ?? ""
        let filled = tags.fill(prompt.isEmpty ? name : prompt, topic: topic)
        return filled.isEmpty ? "Empty" : filled
    }

    /// Every TRDT run of one response, in file order, resolved. Pass the INFO
    /// `DialogueStore.responseSource(ofInfo:)` gives, so a shared line has text.
    ///
    /// A run whose text does not resolve becomes an empty string rather than
    /// being dropped, because the runs are also the count a readout reports and
    /// silently shortening a three-line response to two would misreport it.
    public static func responseRuns(
        _ info: TopicInfo,
        strings: LocalizedStrings?,
        tags: DialogueTextTags = .none,
        topic: DialogueTopic? = nil
    ) -> [String] {
        info.responses.map {
            tags.fill(text($0.text, kind: .ilstrings, strings: strings) ?? "", topic: topic)
        }
    }

    /// Resolves one lstring, with or without string tables; a plugin that is
    /// not localized writes text inline. A separate copy from
    /// `JournalMenuModel.text(_:kind:strings:)`, because the menus read
    /// different fields from different tables.
    public static func text(
        _ value: LString?,
        kind: StringTable.Kind,
        strings: LocalizedStrings?
    ) -> String? {
        if let strings {
            return strings.resolve(value, kind: kind)
        }
        guard case let .inline(inline) = value else { return nil }
        return inline
    }
}

@MainActor
extension DialogueMenuModel {
    /// Every offered topic of one selection as menu rows.
    ///
    /// The selection's order is kept as it arrives: `DialogueRuntime` already
    /// sorts by descending DIAL priority and ascending FormID, and re-sorting
    /// here would be a second ordering rule to keep in step with that one.
    public static func rows(
        _ selection: DialogueSelection,
        runtime: any DialogueAccess,
        strings: LocalizedStrings?,
        tags: DialogueTextTags = .none
    ) -> [DialogueTopicEntry] {
        selection.offers.compactMap { offer in
            guard let topic = runtime.dialogue.topic(offer.topic) else { return nil }
            // A response with no line to say hides its topic.
            guard
                let spoken = runtime.dialogue.responseSource(ofInfo: offer.info),
                responseRuns(spoken, strings: strings).contains(where: { !$0.isEmpty })
            else { return nil }
            let info = runtime.dialogue.info(offer.info)
            return DialogueTopicEntry(
                info: offer.info,
                text: rowText(topic: topic, info: info, strings: strings, tags: tags),
                endsConversation: info?.flags.contains(.goodbye) ?? false,
                isNew: !runtime.hasBeenSaid(offer.info)
            )
        }
    }

    /// One conversation as it opens: the speaker's offered topics and the
    /// greeting from `DialogueRuntime.greeting(for:)`, if any. A speaker with no
    /// greeting or no topics still opens the menu, which says the list is empty.
    public static func build(
        speaker: ReferenceKey,
        name: String,
        runtime: any DialogueAccess,
        strings: LocalizedStrings?,
        tags: DialogueTextTags = .none,
        greets: Bool = true
    ) -> DialogueMenuModel {
        var model = DialogueMenuModel(
            speaker: name.isEmpty ? speaker.description : name,
            speakerKey: speaker,
            topics: rows(
                runtime.topics(for: speaker), runtime: runtime, strings: strings, tags: tags
            )
        )
        if
            greets,
            let greeting = runtime.greeting(for: speaker),
            let info = runtime.dialogue.responseSource(ofInfo: greeting.info)
        {
            model.beginResponse(
                info: greeting.info,
                runs: responseRuns(
                    info, strings: strings, tags: tags,
                    topic: runtime.dialogue.topic(ofInfo: greeting.info)
                ),
                isGreeting: true
            )
        }
        return model
    }
}
