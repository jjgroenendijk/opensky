// SOUN, SNDR, and SNCT records, and SOUN -> SNDR -> audio-file resolution.
// Track paths become VFS keys, so callers skip the path rules.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated public enum SoundResolveError: Error, Equatable {
    case soundNotFound(FormID)
    case descriptorNotFound(FormID, sound: FormID)
}

nonisolated public struct ResolvedSound: Sendable {
    let sound: SoundMarker
    public let descriptor: SoundDescriptor
    public let audioCategory: AudioCategory?
    public let filePaths: [String]
}

nonisolated public final class SoundRecordStore {
    public let sounds: [UInt32: SoundMarker]
    public let descriptors: [UInt32: SoundDescriptor]
    public let categories: [UInt32: SoundCategory]
    /// The categories in load order, and record order in each plugin; an override keeps
    /// the place of the record it replaces.
    let categoryOrder: [FormID]
    /// The categories the default objects give a rule, such as the menu pause.
    public let categoryRoles: [SoundCategoryRole: FormID]
    /// Lowercased `SNDR` and `SOUN` editor IDs, the names the game plays sounds by
    /// (docs/skyrim/formats/sound.md#soun). A descriptor keeps a name a marker shares.
    let soundNames: [String: FormID]
    public let skippedRecords: SkippedRecords

    public convenience init(file: ESMFile) {
        self.init(loadOrder: LoadOrderPlugins(file: file))
    }

    public init(loadOrder: LoadOrderPlugins) {
        var skipped = SkippedRecords()
        sounds = loadOrder
            .indexRecords(of: "SOUN", skipped: &skipped) { try SoundMarker(record: $0) }
        descriptors = loadOrder.indexRecords(of: "SNDR", skipped: &skipped) {
            try SoundDescriptor(record: $0)
        }
        let categoryList = loadOrder.decodeRecords(of: "SNCT", skipped: &skipped) {
            try SoundCategory(record: $0, localized: $1)
        }
        categories = Dictionary(
            categoryList.map { ($0.formID.rawValue, $0) }, uniquingKeysWith: { _, last in last }
        )
        categoryOrder = categoryList.map(\.formID)
        categoryRoles = SoundCategoryRole.roles(in: loadOrder, skipped: &skipped)
        skippedRecords = skipped
        soundNames = Self.names(descriptors.values.map { ($0.editorID, $0.formID) })
            .merging(Self.names(sounds.values.map { ($0.editorID, $0.formID) })) { kept, _ in
                kept
            }
    }

    /// The sound the game plays for `name`: a descriptor, or a marker's descriptor.
    public func resolve(named name: String) -> ResolvedSound? {
        soundNames[name.lowercased()].flatMap { id in attempt { try resolveAny(id) } }
    }

    /// The lowest FormID keeps a name two records share, so the table does not depend
    /// on dictionary order.
    private static func names(_ records: [(String?, FormID)]) -> [String: FormID] {
        var names: [String: FormID] = [:]
        for (editorID, formID) in records {
            guard let key = editorID?.lowercased() else { continue }
            if let kept = names[key], kept.rawValue <= formID.rawValue {
                continue
            }
            names[key] = formID
        }
        return names
    }

    public func sound(_ id: FormID) -> SoundMarker? {
        sounds[id.rawValue]
    }

    public func descriptor(_ id: FormID) -> SoundDescriptor? {
        descriptors[id.rawValue]
    }

    func category(_ id: FormID) -> SoundCategory? {
        categories[id.rawValue]
    }

    public func resolve(sound id: FormID) throws -> ResolvedSound {
        guard let sound = sound(id) else {
            throw SoundResolveError.soundNotFound(id)
        }
        let descriptorID = sound.descriptor ?? FormID(0)
        guard let descriptor = descriptor(descriptorID) else {
            throw SoundResolveError.descriptorNotFound(descriptorID, sound: id)
        }
        return resolved(sound: sound, descriptor: descriptor)
    }

    /// Resolves a FormID that names either a SNDR or a SOUN marker. Activator,
    /// door, and container sound fields do not say which. Throws `soundNotFound`
    /// for anything else.
    public func resolveAny(_ id: FormID) throws -> ResolvedSound {
        // A direct SNDR gets a synthetic marker, so both paths return one shape.
        if let descriptor = descriptors[id.rawValue] {
            return resolved(
                sound: SoundMarker(formID: id, editorID: nil, descriptor: id),
                descriptor: descriptor
            )
        }
        return try resolve(sound: id)
    }

    /// Walks SNCT.PNAM until it reaches one of vanilla's four menu categories.
    /// A visited set makes malformed mod cycles terminate without inventing a
    /// category; callers choose their own fallback.
    func audioCategory(for descriptor: SoundDescriptor) -> AudioCategory? {
        var current = descriptor.category
        var visited: Set<UInt32> = []
        while let id = current, visited.insert(id.rawValue).inserted {
            guard let category = category(id) else { return nil }
            if
                category.flags.contains(.shouldAppearOnMenu),
                let audioCategory = AudioCategory(
                    soundCategoryEditorID: category.editorID
                )
            {
                return audioCategory
            }
            current = category.parent
        }
        return nil
    }

    private func resolved(
        sound: SoundMarker,
        descriptor: SoundDescriptor
    ) -> ResolvedSound {
        ResolvedSound(
            sound: sound,
            descriptor: descriptor,
            audioCategory: audioCategory(for: descriptor),
            filePaths: descriptor.tracks.compactMap(Self.canonicalSoundPath)
        )
    }

    /// Normalizes an SNDR ANAM filename into a `sound\...` VFS key. A leading
    /// separator is stripped; a `:` names a drive and is rejected.
    private static func canonicalSoundPath(_ track: String) -> String? {
        guard
            let normalized = attempt({ try VirtualFileSystem.normalize(track) }),
            !normalized.contains(":")
        else {
            return nil
        }
        // VFS keys are relative to Data, so a `data\` prefix goes.
        if normalized.hasPrefix("data\\sound\\") {
            return String(normalized.dropFirst("data\\".count))
        }
        if normalized.hasPrefix("sound\\") {
            return normalized
        }
        return attempt { try VirtualFileSystem.normalize("sound\\\(normalized)") }
    }
}

nonisolated extension SoundRecordStore {
    /// The audio menu rows: each category with the show-in-menu flag, in load order
    /// (docs/skyrim/formats/sound.md#snct). `text` resolves a `FULL`.
    public func audioMenuCategories(text: (LString?) -> String?) -> [AudioMenuCategory] {
        categoryOrder.compactMap { id in
            guard
                let category = categories[id.rawValue],
                category.flags.contains(.shouldAppearOnMenu) else { return nil }
            return AudioMenuCategory(
                key: SoundCategoryMix.menuKey(of: category),
                formID: id.rawValue,
                title: AudioMenuCategory.label(text(category.name)),
                defaultValue: Double(category.defaultMenuValue ?? 1)
            )
        }
    }
}
