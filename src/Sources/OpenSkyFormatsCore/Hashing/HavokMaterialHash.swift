// A NIF collision material is the CRC32 of the lowercase Creation Kit material
// name, so a plugin can add materials without a NIF change. The CRC variant
// has no pre- or post-inversion. Source: docs/skyrim/formats/material-type.md.

nonisolated public enum HavokMaterialHash: Sendable {
    /// The Havok material value a NIF stores for `name`, which is `MATT.MNAM`.
    public static func value(ofMaterialName name: String) -> UInt32 {
        name.lowercased().utf8.reduce(0) { GameCRC32.update($0, byte: $1) }
    }
}
