// FLST form lists: an editor ID and repeating LNAM FormIDs. Papyrus reads the
// list by index, so nulls and every other entry stay in file order.
// References: UESP "Skyrim Mod:Mod File Format/FLST"; xEdit `wbRecord(FLST, ...)`.
// Layout documented in docs/skyrim/formats/records.md.

import Foundation
public import OpenSkyFormatsCore

nonisolated public struct FormList: Equatable, Sendable {
    public let formID: FormID
    public let editorID: String?
    /// LNAM entries in file order. Nil is a legal null FormID element, not a
    /// missing entry. The format permits nulls even when a particular load
    /// order contains none.
    public let entries: [FormID?]
    /// Number of LNAM payload tails shorter than one complete FormID.
    public let malformedEntryCount: Int
    public let skipped: FieldTally

    public init(record: ESMRecord) throws {
        guard record.type == "FLST" else {
            throw ESMError.malformed("expected FLST record, got \(record.type)")
        }
        formID = FormID(record.formID)
        var decodedEditorID: String?
        var decodedEntries: [FormID?] = []
        var malformedEntryCount = 0
        var skipped = FieldTally()
        for field in try record.fields() {
            switch field.type {
            case "EDID":
                var reader = BinaryReader(field.data)
                decodedEditorID = try reader.readZString()
            case "LNAM":
                var reader = BinaryReader(field.data)
                for _ in 0 ..< (field.data.count / 4) {
                    let entry = try FormID(reader.readUInt32())
                    decodedEntries.append(entry.isNull ? nil : entry)
                }
                if !field.data.count.isMultiple(of: 4) {
                    malformedEntryCount += 1
                }
            default:
                skipped.note(.unknownField(field.type))
            }
        }
        self.skipped = skipped
        editorID = decodedEditorID
        entries = decodedEntries
        self.malformedEntryCount = malformedEntryCount
    }
}
