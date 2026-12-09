// Read-only index of every carryable base record in one plugin, behind one view.
// Containers are indexed separately with `container(_:)`. Every item stacks by
// base FormID (`ItemDefinition.stackKey`), which holds until per-instance data
// exists (docs/engine/runtime-state.md). Single-plugin, raw-FormID keyed.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The ENCH link a weapon or armor carries, resolved against the load order when
/// a resolver was supplied.
nonisolated public struct ItemEnchantment: Equatable, Sendable {
    /// EITM exactly as the record writes it, relative to its own plugin.
    let link: FormID
    /// EAMT, the fully charged value. Weapons only: ARMO has no charge field.
    public let charge: UInt16?
    /// The winning ENCH identity, or nil when no resolver was supplied or the
    /// link is dangling.
    public let resolvedID: ResolvedFormID?
}

/// Resolves an item's EITM through an `EnchantmentStore`. Held by
/// `ItemDefinitionStore` so the per-record projections can name the winning
/// enchantment without each of them knowing about the load order.
nonisolated public struct ItemEnchantmentResolver: Sendable {
    public let store: EnchantmentStore
    /// The plugin the records being indexed came from; EITM is relative to it.
    public let pluginName: String

    func resolve(_ link: FormID?, charge: UInt16?) -> ItemEnchantment? {
        guard let link else { return nil }
        return ItemEnchantment(
            link: link,
            charge: charge,
            resolvedID: store.resolvedID(link, fromPlugin: pluginName)
        )
    }

    public init(store: EnchantmentStore, pluginName: String) {
        self.store = store
        self.pluginName = pluginName
    }
}

/// One carryable base record, reduced to what inventory needs from all of
/// them. The `family` tag says which record type it came from, so a consumer
/// that needs the full decode can go back to the typed record.
nonisolated public struct ItemDefinition: Equatable, Sendable {
    /// Which record family the definition came from.
    public enum Family: String, Equatable, CaseIterable, Sendable {
        case armor = "ARMO"
        case ammunition = "AMMO"
        case apparatus = "APPA"
        case book = "BOOK"
        case ingestible = "ALCH"
        case ingredient = "INGR"
        case key = "KEYM"
        /// Only a `LIGH` flagged as carried, such as a torch.
        case light = "LIGH"
        case miscellaneous = "MISC"
        case soulGem = "SLGM"
        case scroll = "SCRL"
        case weapon = "WEAP"

        /// The top group this family lives in. `FourCC` only builds from a
        /// string literal, so the mapping is spelled out rather than derived
        /// from `rawValue`.
        public var recordType: FourCC {
            switch self {
            case .armor: "ARMO"
            case .ammunition: "AMMO"
            case .apparatus: "APPA"
            case .book: "BOOK"
            case .ingestible: "ALCH"
            case .ingredient: "INGR"
            case .key: "KEYM"
            case .light: "LIGH"
            case .miscellaneous: "MISC"
            case .soulGem: "SLGM"
            case .scroll: "SCRL"
            case .weapon: "WEAP"
            }
        }
    }

    public let formID: FormID
    public let family: Family
    public let editorID: String?
    /// FULL — display name. Nil on records that never surface in a menu.
    public let name: LString?
    /// Gold value before enchantment adjustments.
    public let value: Int32
    /// Carry weight.
    public let weight: Float
    /// KYWD links (vendor category, material, weapon type).
    public let keywords: [FormID]
    /// EITM and, on a weapon, EAMT. Nil on an unenchanted record and on every
    /// family that has no enchantment field at all.
    public let enchantment: ItemEnchantment?
    /// The ground model, relative to `Data/`, that the inventory preview turns. An
    /// armour piece names its male world model.
    public let modelPath: String?
    /// `YNAM`, the item's own pickup sound. Nil uses its kind's default.
    public var pickUpSound: FormID?
    /// `ZNAM`, the item's own putdown sound. Nil uses its kind's default.
    public var putDownSound: FormID?
    /// The item card's text: a book's `CNAM`, or a weapon's or armour's `DESC`, which
    /// the card shows in place of the enchantment text. Nil on every other item.
    public var description: LString?
    /// False on a weapon or ammunition the player cannot see or use, such as a creature's
    /// claws. The inventory lists leave it out.
    public var isPlayable = true
    /// `OBND`: a dropped item needs its 3D radius of room (docs/engine/dropped-items.md).
    public var bounds: ObjectBounds?
    /// A carried light's `DATA` time: the seconds it burns in the player's hand. Negative
    /// never runs out. Nil on every other item (docs/formats/lighting.md).
    public var burnSeconds: Float?

    /// The same definition with a FULL string ID replaced by its text. A missing
    /// table or ID keeps the ID, so callers still fall back to the editor ID.
    func resolvingName(with strings: LocalizedStrings) -> ItemDefinition {
        var described = self
        if
            description?.tableIDValue != nil,
            let text = strings.resolve(description, kind: .dlstrings)
        {
            described.description = .inline(text)
        }
        guard name?.tableIDValue != nil, let text = strings.resolve(name) else { return described }
        var resolved = ItemDefinition(
            formID: formID, family: family, editorID: editorID, name: .inline(text),
            value: value, weight: weight, keywords: keywords, enchantment: enchantment,
            modelPath: modelPath
        )
        resolved.pickUpSound = pickUpSound
        resolved.putDownSound = putDownSound
        resolved.description = described.description
        resolved.isPlayable = isPlayable
        resolved.bounds = bounds
        resolved.burnSeconds = burnSeconds
        return resolved
    }

    /// v1 stacking key: the base FormID. See the file header for why this is
    /// provisional.
    var stackKey: UInt32 {
        formID.rawValue
    }
}

nonisolated public final class ItemDefinitionStore {
    /// Vanilla gold, `Gold001`: an ordinary `MISC` stack. Checked on the install:
    /// `MISC 0000000F — decoded MISC: editorID Gold001, value 1, weight 0.00`.
    public static let vanillaGoldFormID = FormID(0x0000_000F)

    /// Carryable item definitions, keyed by raw FormID.
    public internal(set) var definitions: [UInt32: ItemDefinition]
    /// CONT decodes, keyed by raw FormID.
    public let containers: [UInt32: Container]
    /// WEAP decodes, keyed by raw FormID. Kept beside the unified view, because melee
    /// needs DNAM and INAM fields that `ItemDefinition` does not carry.
    public let weapons: [UInt32: Weapon]
    /// AMMO decodes, keyed by raw FormID, for archery's DATA `damage` and PROJ link.
    public let ammunition: [UInt32: Ammunition]
    /// ALCH decodes, keyed by raw FormID, for a potion's EFID/EFIT effect list.
    public private(set) var ingestibles: [UInt32: Ingestible]
    /// INGR decodes, keyed by raw FormID.
    public let ingredients: [UInt32: Ingredient]
    /// BOOK decodes, keyed by raw FormID, for the spell tome DATA union.
    public let books: [UInt32: Book]
    /// The model of each book's `INAM` static, keyed by the book's raw FormID.
    public let bookModels: [UInt32: String]
    /// ARMO decodes, keyed by raw FormID, for the BOD2 armor type the armor skills
    /// level on.
    public let armor: [UInt32: Armor]
    /// SLGM decodes, keyed by raw FormID, for soul level and capacity.
    public let soulGems: [UInt32: SoulGem]
    /// APPA decodes, keyed by raw FormID, for quality.
    public let apparatus: [UInt32: Apparatus]
    /// SCRL decodes, keyed by raw FormID, for the item card's effects.
    public let scrolls: [UInt32: Scroll]
    /// PROJ decodes, keyed by raw FormID. Not carryable, but an arrow's shot needs
    /// its PROJ, so it is indexed here.
    public let projectiles: [UInt32: Projectile]

    /// The pickup and putdown sounds of items that name none of their own.
    public internal(set) var soundDefaults = ItemSoundDefaults()
    /// The player's voice types, from the same Default Objects record.
    public internal(set) var playerVoices = PlayerVoiceDefaults()

    /// The weapon terms of `enchantedValue(of:settings:)`, from the load order.
    public var enchantedValueSettings = EnchantedValueSettings.vanilla
    /// A potion with this keyword goes under the inventory's Misc tab
    /// (docs/engine/inventory-menu.md#item-kinds-and-tabs).
    public var miscPotionKeyword: FormID?

    /// Potions brewed this session, which no plugin holds (`registerCreated(_:)`).
    public private(set) var createdPotions: Set<UInt32> = []

    /// Records that failed to decode, by family, so the real-data sweep can assert zero.
    public let skippedCounts: [ItemDefinition.Family: Int]
    /// Every skipped record with its first error per type, CONT and PROJ included.
    public let skippedRecords: SkippedRecords

    /// The load-order resolver behind `ItemDefinition.enchantment`, or nil when
    /// the store was built without one and the links stay unresolved.
    public let enchantments: ItemEnchantmentResolver?

    /// Builds the index. Supply `enchantments` to have every weapon and armor
    /// EITM resolved to the winning ENCH identity while the index is built;
    /// without it the links are still carried, just unresolved. Supply `strings`
    /// to turn each FULL string ID into its text.
    public convenience init(
        file: ESMFile,
        enchantments: ItemEnchantmentResolver? = nil,
        strings: LocalizedStrings? = nil
    ) {
        self.init(
            loadOrder: LoadOrderPlugins(file: file),
            enchantments: enchantments,
            strings: strings
        )
    }

    /// Every plugin's item records in the load-order space; a later plugin wins.
    public init(
        loadOrder: LoadOrderPlugins,
        enchantments: ItemEnchantmentResolver? = nil,
        strings: LocalizedStrings? = nil
    ) {
        self.enchantments = enchantments
        var skipped = SkippedRecords()
        var definitions: [UInt32: ItemDefinition] = [:]
        for family in ItemDefinition.Family.allCases {
            let decoded = Self.decodeAll(family.recordType, in: loadOrder, skipped: &skipped) {
                try ItemDefinitionViews.definition(
                    record: $0,
                    family: family,
                    localized: $1,
                    enchantments: enchantments
                )
            }.compactMapValues(\.self)
            definitions.merge(decoded) { _, later in later }
        }
        self.definitions = strings.map { strings in
            definitions.mapValues { $0.resolvingName(with: strings) }
        } ?? definitions
        skippedCounts = Dictionary(
            uniqueKeysWithValues: ItemDefinition.Family.allCases.map {
                ($0, skipped.count(of: $0.recordType))
            }
        )
        containers = Self.decodeAll("CONT", in: loadOrder, skipped: &skipped) {
            try Container(record: $0, localized: $1)
        }
        projectiles = Self.decodeAll("PROJ", in: loadOrder, skipped: &skipped) { record, _ in
            try Projectile(record: record)
        }
        skippedRecords = skipped
        // The family loop above already counted these decoders' failures.
        var repeated = SkippedRecords()
        armor = Self.inheritingTemplates(Self.decodeAll("ARMO", in: loadOrder, skipped: &repeated) {
            try Armor(record: $0, localized: $1)
        })
        let ownWeapons = Self.decodeAll("WEAP", in: loadOrder, skipped: &repeated) {
            try Weapon(record: $0, localized: $1)
        }
        weapons = Self.inheritingTemplates(ownWeapons)
        ammunition = Self.decodeAll("AMMO", in: loadOrder, skipped: &repeated) {
            try Ammunition(record: $0, localized: $1)
        }
        ingestibles = Self.decodeAll("ALCH", in: loadOrder, skipped: &repeated) {
            try Ingestible(record: $0, localized: $1)
        }
        ingredients = Self.decodeAll("INGR", in: loadOrder, skipped: &repeated) {
            try Ingredient(record: $0, localized: $1)
        }
        (books, bookModels) = Self.decodeBooks(in: loadOrder, skipped: &repeated)
        soulGems = Self.decodeAll("SLGM", in: loadOrder, skipped: &repeated) {
            try SoulGem(record: $0, localized: $1)
        }
        apparatus = Self.decodeAll("APPA", in: loadOrder, skipped: &repeated) {
            try Apparatus(record: $0, localized: $1)
        }
        scrolls = Self.decodeAll("SCRL", in: loadOrder, skipped: &repeated) {
            try Scroll(record: $0, localized: $1)
        }
        soundDefaults = ItemSoundDefaults(loadOrder: loadOrder)
        playerVoices = PlayerVoiceDefaults(loadOrder: loadOrder)
        applyTemplatedViews(ownWeapons: ownWeapons, strings: strings)
    }

    /// The armour type of a worn piece — heavy, light or clothing — or nil when
    /// the item is not armour or its record carries no BOD2 body template.
    public func armorType(_ id: FormID) -> ArmorType? {
        ValueReads(owner: self).armorType(id)
    }

    /// The SPEL a spell tome teaches, or nil. The link is plugin-relative and raw;
    /// the caller resolves it.
    public func teachesSpell(_ id: FormID) -> FormID? {
        guard case let .spell(spell) = books[id.rawValue]?.teaches else { return nil }
        return spell
    }

    /// The skill's actor value index a skill book raises, or nil.
    public func teachesSkill(_ id: FormID) -> Int32? {
        guard case let .skill(skill) = books[id.rawValue]?.teaches else { return nil }
        return skill
    }

    public func definition(_ id: FormID) -> ItemDefinition? {
        definitions[id.rawValue]
    }

    /// Adds a brewed potion, or replaces one with the same FormID. A plugin record wins.
    public func registerCreated(_ potion: Ingestible) {
        let raw = potion.formID.rawValue
        guard createdPotions.contains(raw) || definitions[raw] == nil else { return }
        createdPotions.insert(raw)
        ingestibles[raw] = potion
        definitions[raw] = ItemDefinitionViews.view(potion)
    }

    /// Drops every brewed potion, before a save's own list is registered.
    public func removeCreatedPotions() {
        for raw in createdPotions {
            ingestibles[raw] = nil
            definitions[raw] = nil
        }
        createdPotions = []
    }

    /// A linear scan, for a console-style command that names an item by editor ID.
    public func definition(editorID: String) -> ItemDefinition? {
        let wanted = editorID.lowercased()
        return definitions.values.first { $0.editorID?.lowercased() == wanted }
    }

    public func container(_ id: FormID) -> Container? {
        containers[id.rawValue]
    }

    /// The decoded WEAP behind an equipped item, or nil when the item is not a
    /// weapon.
    public func weapon(_ id: FormID) -> Weapon? {
        weapons[id.rawValue]
    }

    /// The arrow `id` names: its AMMO damage and its PROJ flight profile. Nil when
    /// `id` is not ammunition, or its PROJ is missing, hitscan, or has no speed.
    public func archeryAmmunition(_ id: FormID) -> ArcheryAmmunition? {
        guard
            let ammo = ammunition[id.rawValue],
            let link = ammo.projectile,
            let projectile = projectiles[link.rawValue],
            projectile.isBallistic
        else { return nil }
        return ArcheryAmmunition(ammunition: ammo, projectile: projectile)
    }

    /// The PROJ `id` names, as a flight profile, reached from an MGEF. Nil when the
    /// record is missing, hitscan, or has no launch speed; the spell is then refused
    /// and counted.
    public func projectileProfile(_ id: FormID) -> ProjectileProfile? {
        guard let projectile = projectiles[id.rawValue], projectile.isBallistic else {
            return nil
        }
        return ProjectileProfile(record: projectile)
    }

    /// Every definition of one family, in FormID order — a stable listing for
    /// the record dump and the sweep test.
    public func definitions(of family: ItemDefinition.Family) -> [ItemDefinition] {
        definitions.values
            .filter { $0.family == family }
            .sorted { $0.formID.rawValue < $1.formID.rawValue }
    }

    /// The ENCH behind an item's EITM, or nil when unenchanted or built without a
    /// resolver.
    public func enchantment(of definition: ItemDefinition) -> ResolvedEnchantment? {
        guard
            let resolver = enchantments,
            let resolvedID = definition.enchantment?.resolvedID
        else { return nil }
        return resolver.store.enchantment(resolvedID)
    }

    /// The books and the model path each one's inventory art names.
    private static func decodeBooks(
        in loadOrder: LoadOrderPlugins, skipped: inout SkippedRecords
    ) -> (books: [UInt32: Book], models: [UInt32: String]) {
        let books = decodeAll("BOOK", in: loadOrder, skipped: &skipped) {
            try Book(record: $0, localized: $1)
        }
        return (books, bookModelPaths(books, in: loadOrder))
    }

    private static func decodeAll<Value>(
        _ type: FourCC,
        in loadOrder: LoadOrderPlugins,
        skipped: inout SkippedRecords,
        using decode: (ESMRecord, Bool) throws -> Value
    ) -> [UInt32: Value] {
        loadOrder.indexRecords(of: type, skipped: &skipped, using: decode)
    }
}

/// Per-family projections into `ItemDefinition`. Static functions in one
/// enum rather than an `ItemViewConvertible` protocol: the record structs
/// are plain decoders and none of them should grow a store-shaped conformance.
nonisolated enum ItemDefinitionViews {
    static func definition(
        record: ESMRecord,
        family: ItemDefinition.Family,
        localized: Bool,
        enchantments: ItemEnchantmentResolver?
    ) throws -> ItemDefinition? {
        switch family {
        case .armor:
            try view(Armor(record: record, localized: localized), enchantments)
        case .ammunition:
            try view(Ammunition(record: record, localized: localized))
        case .apparatus:
            try view(Apparatus(record: record, localized: localized))
        case .book:
            try view(Book(record: record, localized: localized))
        case .ingestible:
            try view(Ingestible(record: record, localized: localized))
        case .ingredient:
            try view(Ingredient(record: record, localized: localized))
        case .key:
            try view(KeyItem(record: record, localized: localized))
        case .light:
            try view(LightRecord(record: record, localized: localized))
        case .miscellaneous:
            try view(MiscItem(record: record, localized: localized))
        case .soulGem:
            try view(SoulGem(record: record, localized: localized))
        case .scroll:
            try view(Scroll(record: record, localized: localized))
        case .weapon:
            try view(Weapon(record: record, localized: localized), enchantments)
        }
    }

    static func view(
        _ armor: Armor,
        _ enchantments: ItemEnchantmentResolver?
    ) -> ItemDefinition {
        var definition = ItemDefinition(
            formID: armor.formID,
            family: .armor,
            editorID: armor.editorID,
            name: armor.name,
            value: armor.itemValue.value,
            weight: armor.itemValue.weight,
            keywords: armor.keywords.keywords,
            enchantment: enchantment(armor.enchantment, charge: nil, enchantments),
            modelPath: (armor.details.maleWorldModel ?? armor.details.femaleWorldModel)?.path
        ).with(pickUp: armor.details.pickupSound, putDown: armor.details.dropSound)
        definition.description = armor.details.description
        definition.bounds = armor.details.bounds
        return definition
    }

    /// The enchantment view for one record. The link is carried whether or not
    /// a resolver was supplied, so a store built without one still reports
    /// which items are enchanted.
    fileprivate static func enchantment(
        _ link: FormID?,
        charge: UInt16?,
        _ resolver: ItemEnchantmentResolver?
    ) -> ItemEnchantment? {
        guard let link else { return nil }
        guard let resolver else {
            return ItemEnchantment(link: link, charge: charge, resolvedID: nil)
        }
        return resolver.resolve(link, charge: charge)
    }

    fileprivate static func view(_ ammunition: Ammunition) -> ItemDefinition {
        var definition = view(
            ammunition.formID, .ammunition, ammunition.fields, ammunition.itemValue
        )
        definition.isPlayable = !ammunition.flags.contains(.nonPlayable)
        definition.description = ammunition.description
        return definition
    }

    fileprivate static func view(_ book: Book) -> ItemDefinition {
        var definition = view(book.formID, .book, book.fields, book.itemValue)
        definition.description = book.inventoryDescription
        return definition
    }

    fileprivate static func view(_ ingestible: Ingestible) -> ItemDefinition {
        view(ingestible.formID, .ingestible, ingestible.fields, ingestible.itemValue)
    }

    fileprivate static func view(_ ingredient: Ingredient) -> ItemDefinition {
        view(ingredient.formID, .ingredient, ingredient.fields, ingredient.itemValue)
    }

    fileprivate static func view(_ item: MiscItem) -> ItemDefinition {
        view(item.formID, .miscellaneous, item.fields, item.itemValue)
    }

    /// A fixed light that cannot be carried is not an item.
    fileprivate static func view(_ light: LightRecord) -> ItemDefinition? {
        guard light.flags.contains(.canBeCarried) else { return nil }
        var definition = ItemDefinition(
            formID: light.formID, family: .light, editorID: light.editorID,
            name: light.details.name, value: light.itemValue.value,
            weight: light.itemValue.weight, keywords: [], enchantment: nil,
            modelPath: light.details.model?.path
        )
        definition.bounds = light.details.bounds
        definition.burnSeconds = Float(light.time)
        return definition
    }

    fileprivate static func view(_ key: KeyItem) -> ItemDefinition {
        view(key.formID, .key, key.fields, key.itemValue)
    }

    fileprivate static func view(_ gem: SoulGem) -> ItemDefinition {
        view(gem.formID, .soulGem, gem.fields, gem.itemValue)
    }

    fileprivate static func view(_ apparatus: Apparatus) -> ItemDefinition {
        var definition = view(apparatus.formID, .apparatus, apparatus.fields, apparatus.itemValue)
        definition.description = apparatus.description
        return definition
    }

    fileprivate static func view(_ scroll: Scroll) -> ItemDefinition {
        view(scroll.formID, .scroll, scroll.header.fields, scroll.itemValue)
    }

    static func view(
        _ weapon: Weapon,
        _ enchantments: ItemEnchantmentResolver?
    ) -> ItemDefinition {
        var definition = view(
            weapon.formID,
            .weapon,
            weapon.fields,
            weapon.itemValue,
            enchantment(
                weapon.enchantment,
                charge: weapon.enchantmentCharge,
                enchantments
            )
        )
        definition.isPlayable = !weapon.flags.contains(.nonPlayable)
        definition.description = weapon.description
        return definition
    }

    /// Shared projection for the families that compose
    /// `InventoryItemFields`. ARMO has its own because its decoder predates
    /// that helper and keeps its fields flat.
    fileprivate static func view(
        _ formID: FormID,
        _ family: ItemDefinition.Family,
        _ fields: InventoryItemFields,
        _ itemValue: ItemValue,
        _ enchantment: ItemEnchantment? = nil
    ) -> ItemDefinition {
        var definition = ItemDefinition(
            formID: formID,
            family: family,
            editorID: fields.editorID,
            name: fields.name,
            value: itemValue.value,
            weight: itemValue.weight,
            keywords: fields.keywords.keywords,
            enchantment: enchantment,
            modelPath: fields.modelPath
        ).with(pickUp: fields.pickupSound, putDown: fields.dropSound)
        definition.bounds = fields.bounds
        return definition
    }
}

nonisolated extension ItemDefinition {
    func with(pickUp: FormID?, putDown: FormID?) -> Self {
        var sounded = self
        sounded.pickUpSound = pickUp
        sounded.putDownSound = putDown
        return sounded
    }
}
