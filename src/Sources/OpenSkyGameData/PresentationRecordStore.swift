// The load-order records behind cameras, combat styles, messages, and body parts:
// CAMS and CPTH, CSTY, MESG, LSCR with the STAT models loading screens show, and
// BPTD. Built once off one `RecordIndex`; a STAT decodes only when a loading screen
// shows it. See docs/skyrim/formats/camera-records.md,
// combat-style.md, messages.md, and body-parts.md.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public struct PresentationRecordStore: Sendable {
    public static let recordTypes: Set<FourCC> = CameraPathStore.types
        .union(["CSTY", "DOBJ", "MESG", "LSCR", "STAT", "BPTD"])

    public let cameras: CameraPathStore
    public let combatStyles: TypedRecordStore<CombatStyle>
    /// The style of an actor that names none: the default object `CSTY`.
    public let defaultCombatStyle: ResolvedRecord<CombatStyle>?
    public let messages: TypedRecordStore<GameMessage>
    public let loadScreens: TypedRecordStore<LoadScreen>
    /// The index the STAT records are read from, one at a time, for a loading screen's
    /// `NNAM` object. Skyrim.esm holds tens of thousands of STATs and loading screens
    /// name a few hundred. A shout at a static reads its box here too.
    private let index: RecordIndex
    /// The hit, sever, and explode parts a race's `GNAM` names.
    public let bodyParts: TypedRecordStore<BodyPartData>

    public init(index: RecordIndex) {
        cameras = CameraPathStore(index: index)
        combatStyles = TypedRecordStore(
            index: index, types: ["CSTY"],
            decode: { try CombatStyle(record: $0.record) }, editorID: \.editorID
        )
        defaultCombatStyle = Self.defaultStyle(in: combatStyles)
        messages = TypedRecordStore(
            index: index, types: ["MESG"],
            decode: { try GameMessage(record: $0.record, localized: $0.localized) },
            editorID: \.editorID
        )
        loadScreens = TypedRecordStore(
            index: index, types: ["LSCR"],
            decode: { try LoadScreen(record: $0.record, localized: $0.localized) },
            editorID: \.editorID
        )
        self.index = index
        bodyParts = TypedRecordStore(
            index: index, types: ["BPTD"],
            decode: { try BodyPartData(record: $0.record, localized: $0.localized) },
            editorID: \.editorID
        )
    }

    public init(plugins: [(name: String, file: ESMFile)]) {
        self.init(index: RecordIndex(plugins: plugins, recordTypes: Self.recordTypes))
    }

    /// The last plugin that names a default style wins.
    private static func defaultStyle(
        in styles: TypedRecordStore<CombatStyle>
    ) -> ResolvedRecord<CombatStyle>? {
        let objects = TypedRecordStore(
            index: styles.index, types: ["DOBJ"],
            decode: { try DefaultObjects(record: $0.record) }, editorID: \.editorID
        )
        return objects.records.reversed().lazy.compactMap {
            styles.resolve($0.record.entry(tag: "CSTY")?.object, fromPlugin: $0.sourcePlugin)
        }.first
    }

    /// The model path a loading screen shows, or nil when its STAT is missing.
    public func model(of screen: ResolvedRecord<LoadScreen>) -> String? {
        index.resolvedID(screen.record.model, fromPlugin: screen.sourcePlugin)
            .flatMap(model(ofStatic:))
    }

    /// The model path of a STAT, or nil when it is missing.
    public func model(ofStatic id: ResolvedFormID) -> String? {
        fields(ofStatic: id) { $0.model()?.path ?? "" }
    }

    /// The `OBND` box of a STAT, or nil when it is missing or has none.
    public func bounds(ofStatic id: ResolvedFormID) -> ObjectBounds? {
        fields(ofStatic: id) { $0.bounds() }
    }

    private func fields<Value>(
        ofStatic id: ResolvedFormID, _ read: (inout RecordFields) -> Value?
    ) -> Value? {
        guard
            case let .decoded(value, _) = index.decodeIndexed(id, using: { indexed in
                var fields = try RecordFields(record: indexed.record, type: "STAT")
                return read(&fields)
            })
        else { return nil }
        return value
    }
}
