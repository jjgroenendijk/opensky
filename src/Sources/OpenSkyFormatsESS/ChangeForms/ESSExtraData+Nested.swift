// Extra data types with lists inside lists, or with a whole change form inside.
// See docs/skyrim/formats/ess-change-forms.md.

import Foundation

nonisolated extension ESSExtraDataLayout {
    /// Nil means the type is not one of these, or a part of it has no known layout.
    static func readNested(
        type: UInt8, from reader: inout ESSReader
    ) throws(ESSError) -> ESSExtraData? {
        switch type {
        case 45:
            try reader.skip(2 * 3, "leveled creature bases")
            let flags = try reader.uint32("leveled creature change flags")
            let base = try ESSActorBaseChange(nestedWith: flags, in: &reader)
            guard base.status.isComplete else { return nil }
        case 92:
            try reader.skip(2 + 4 + 4 + 1 + 3, "dismembered limbs")
            let count = try reader.count("dismembered limbs", minimumElementSize: 5)
            for _ in 0 ..< count {
                try reader.skip(4, "dismembered limb")
                let refs = try reader.count("dismembered limb refs", minimumElementSize: 3)
                try reader.skip(refs * 3, "dismembered limb refs")
            }
        case 135:
            try reader.skip(4 * 3 + 3 + 4, "follower breadcrumbs")
            let size = 2 * (4 * 3 + 3) + 1
            let count = try reader.count("follower breadcrumbs", minimumElementSize: size)
            try reader.skip(count * size, "follower breadcrumbs")
        case 152:
            try skipAttachedArrows(&reader)
        default:
            return nil
        }
        return .other(type: type)
    }

    /// An arrow with no form, or with 0xFFFF after its form, has no more data.
    private static func skipAttachedArrows(_ reader: inout ESSReader) throws(ESSError) {
        let count = try reader.count("attached arrows", minimumElementSize: 3)
        for _ in 0 ..< count {
            guard
                try !reader.refID("attached arrow").isNull,
                try reader.uint16("attached arrow") != 0xFFFF
            else { continue }
            try reader.skip(4 + 4 * 8, "attached arrow")
        }
        try reader.skip(2 + 2, "attached arrows")
    }
}
