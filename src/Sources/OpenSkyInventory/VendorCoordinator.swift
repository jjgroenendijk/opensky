// The world side of the vendor domain: the `VendorWorld` port and the shell
// that reads it for `VendorCore`.
// See docs/skyrim/items/vendor-factions.md and docs/opensky/core/coordinators.md.

public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface

/// What `VendorCoordinator` reads from the running world.
public protocol VendorWorld: AnyObject {
    /// `actor`'s faction memberships, seeded from its record on first use.
    func factionMemberships(of actor: ReferenceKey) -> ActorFactionState?
    /// The owner a placed reference stands for: `.actor` for an ACHR, `.container`
    /// for a REFR, loaded or not. Nil when no plugin places `key`.
    func placedOwner(of key: ReferenceKey) -> InventoryOwner?
    func cellLocation(of key: ReferenceKey) -> CellSceneLocation?
    /// The item's `KWDA` keywords as the plugin wrote them.
    func itemKeywords(of item: FormID) -> [FormID]?
    /// Real seconds the unpaused game has run.
    var unpausedSeconds: Double { get }
    /// Nil without a game clock, which leaves vendor hours ungated.
    var hourOfDay: Float? { get }
    /// Where `actor` stands and the point `place` names. Nil when the actor is not
    /// streamed in.
    func vendorPlaceFacts(of actor: ReferenceKey, for place: VendorPlace) -> VendorPlaceFacts?
    /// The name of the first vendor condition that fails on `merchant`, or nil.
    func failingVendorCondition(
        _ conditions: ConditionList, sourcePlugin: String, merchant: ReferenceKey
    ) -> String?
    /// Game hours since the start, or nil without a game clock.
    var totalGameHours: Double? { get }
    var vendorRestockLedger: VendorRestockLedger { get set }
    /// Returns `chest` to its plugin stock and gold.
    func restockMerchantChest(_ chest: ReferenceKey)
    /// The player's vendor bypass actor values now.
    var playerVendorBypass: VendorBypass { get }
}

/// The shell of the vendor domain: reads the world through `VendorWorld` and
/// hands the facts to `VendorCore`, which decides.
public final class VendorCoordinator {
    public let core: VendorCore
    public let restockSettings: VendorRestockSettings
    private weak var world: (any VendorWorld)?
    private var choices: [ReferenceKey: VendorCore.Choice] = [:]

    public init(
        core: VendorCore,
        world: any VendorWorld,
        restockSettings: VendorRestockSettings = .vanilla
    ) {
        self.core = core
        self.restockSettings = restockSettings
        self.world = world
    }

    /// `actor`'s vendor role, from its seeded memberships: the first vendor
    /// faction that traded at the last choice, else the first one.
    public func vendor(of actor: ReferenceKey) -> Vendor? {
        choice(of: actor)?.found?.vendor
    }

    /// `GetOffersServicesNow`: the kept vendor faction has a buy and sell list. It stands
    /// past its closing hour until another check chooses again.
    /// See docs/skyrim/items/vendor-factions.md#offers-services.
    public func offersServices(_ actor: ReferenceKey) -> Bool {
        let vendor = choices[actor]?.trading ?? choice(of: actor)?.trading
        return vendor?.listKeywords != nil
    }

    /// Why `vendor` does not trade with `actor` as the merchant now, or nil.
    public func unavailability(of vendor: Vendor, merchant actor: ReferenceKey)
        -> VendorUnavailability?
    {
        VendorCore.unavailability(
            of: vendor,
            hour: world?.hourOfDay,
            allowsPlace: vendor.location.map { rule in
                rule.allows(world?.vendorPlaceFacts(of: actor, for: rule.place))
            } ?? false,
            failingCondition: vendor.conditions.conditions.isEmpty ? nil
                : world?.failingVendorCondition(
                    vendor.conditions, sourcePlugin: vendor.sourcePlugin, merchant: actor
                )
        )
    }

    /// The choice `actor` keeps, made again when it no longer stands. Nil for an actor
    /// with no known factions.
    private func choice(of actor: ReferenceKey) -> VendorCore.Choice? {
        guard let world else { return nil }
        let now = world.unpausedSeconds
        if let kept = choices[actor], kept.stands(at: now) {
            return kept
        }
        guard let memberships = world.factionMemberships(of: actor) else {
            choices[actor] = nil
            return nil
        }
        let found = VendorCore.trading(core.resolver.vendors(memberships: memberships)) {
            unavailability(of: $0, merchant: actor)
        }
        let choice = VendorCore.Choice(found: found, madeAt: now)
        choices[actor] = choice
        return choice
    }

    /// The vendor a barter with `actor` runs under and why it does not trade, if so. A
    /// faction named by hand is checked now.
    private func barterVendor(
        of actor: ReferenceKey, faction: ReferenceKey?
    ) -> (vendor: Vendor, refusal: VendorUnavailability?)? {
        guard let vendor = faction.flatMap(core.vendor(faction:)) else {
            return choice(of: actor)?.found
        }
        return (vendor, unavailability(of: vendor, merchant: actor))
    }

    /// Who `actor` trades as. `override` names a vendor faction to use in place
    /// of the one its memberships resolve.
    public func counterparty(
        for actor: ReferenceKey,
        vendorFaction override: ReferenceKey? = nil
    ) -> Result<BarterCounterparty, BarterOpenRefusal> {
        guard world?.vendorPlaceFacts(of: actor, for: .nearSelf) != nil else {
            return .failure(.actorNotLoaded)
        }
        let found = barterVendor(of: actor, faction: override)
        if let found, let refusal = found.refusal {
            return .failure(.notTrading(factionName: found.vendor.factionName, refusal))
        }
        let vendor = found?.vendor
        if let chest = vendor?.merchantChest {
            restockIfDue(chest)
        }
        let vendorStock = vendor.flatMap { stock(at: VendorCore.stockKey(of: $0, actor: actor)) }
        var partner = VendorCore.counterparty(vendor: vendor, actor: actor, stock: vendorStock)
        if
            case var .success(counterparty) = partner, vendor?.merchantChest != nil,
            let own = stock(at: actor)
        {
            counterparty.ownStock = InventoryHolder(key: actor, owner: own.owner, cell: own.cell)
            partner = .success(counterparty)
        }
        return partner
    }

    /// The rules a trade with `vendor` runs under. A nil vendor is a nominated
    /// container, which trades anything.
    func rules(for vendor: Vendor?) -> BarterRules {
        guard let vendor else { return .unrestricted }
        let core = core
        var rules = BarterRules(vendor: vendor) { [weak world] item in
            core.keywords(world?.itemKeywords(of: item))
        }
        rules.bypass = world?.playerVendorBypass ?? VendorBypass()
        return rules
    }

    /// A chest first seen now counts as stocked now; one stocked a full interval ago
    /// returns to its plugin stock. Only a chest restocks: a vendor that sells from
    /// its own inventory keeps what the player sold it.
    public func restockIfDue(_ chest: ReferenceKey) {
        guard let world, let now = world.totalGameHours else { return }
        var ledger = world.vendorRestockLedger
        if let stocked = ledger.stockedAt[chest] {
            guard restockSettings.isDue(stockedAt: stocked, now: now) else { return }
            world.restockMerchantChest(chest)
        }
        ledger.stockedAt[chest] = now
        world.vendorRestockLedger = ledger
    }

    /// Moves every chest's last stocking back one interval, so each restocks on the
    /// next barter.
    @discardableResult
    func makeAllRestocksDue() -> Int {
        guard let world else { return 0 }
        var ledger = world.vendorRestockLedger
        let wait = Double(max(0, restockSettings.days) * 24)
        for (chest, stocked) in ledger.stockedAt {
            ledger.stockedAt[chest] = stocked - wait
        }
        world.vendorRestockLedger = ledger
        return ledger.stockedAt.count
    }

    private func stock(at key: ReferenceKey) -> VendorStock? {
        guard let owner = world?.placedOwner(of: key) else { return nil }
        return VendorStock(owner: owner, cell: world?.cellLocation(of: key))
    }
}
