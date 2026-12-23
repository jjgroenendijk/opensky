// A crime port that knows the owners of references and calls every owned copy a theft.

@testable import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyWorldState

@MainActor
final class FakeCopyCrime: CrimeReporting {
    let owners: [ReferenceKey: ItemOwner]
    private(set) var judged: [ItemOwner] = []
    private(set) var thefts: [InventoryStack] = []
    /// Everything each container report named.
    private(set) var containerThefts: [[StolenStack]] = []
    /// Who owns every reference; nil for nobody.
    var placeOwner: ReferenceOwner?
    /// Owners whose things the player may take.
    var friends: Set<FormID> = []
    var trespassers: Set<ReferenceKey> = []

    /// The actor each story event names for an owner.
    var storyActors: [ReferenceKey: ReferenceKey] = [:]

    func storyActor(of owner: ReferenceOwner) -> ReferenceKey? {
        storyActors[owner.key]
    }

    func storyActor(sharingBaseOf _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    init(owners: [ReferenceKey: ItemOwner]) {
        self.owners = owners
    }

    var world: (any CrimeWorld)? {
        nil
    }

    func verdict(
        on _: ReferenceKey, item _: FormID?, by _: ReferenceKey
    ) -> OwnershipVerdict {
        placeOwner.map(OwnershipVerdict.forbidden) ?? .unowned
    }

    func copyVerdict(
        ownedBy owner: ItemOwner, value _: Int32, by _: ReferenceKey
    ) -> OwnershipVerdict {
        judged.append(owner)
        guard !owner.isPlayer else { return .unowned }
        let person = ReferenceOwner.actor(
            .plugin(name: "skyrim.esm", objectID: owner.form.objectID)
        )
        return friends.contains(owner.form) ? .permitted(person) : .forbidden(person)
    }

    func ownerMark(for owner: ReferenceOwner) -> ItemOwner? {
        guard case let .plugin(_, objectID) = owner.key else { return nil }
        return ItemOwner(form: FormID(objectID), rank: nil)
    }

    func isTrespassing(_ actor: ReferenceKey) -> Bool {
        trespassers.contains(actor)
    }

    func ownOwner(of reference: ReferenceKey) -> ItemOwner? {
        owners[reference]
    }

    func reportTheft(
        of stack: (item: FormID, count: Int32), from _: ReferenceKey,
        owner _: ReferenceOwner?, by _: ReferenceKey
    ) -> CrimeOutcome {
        thefts.append(InventoryStack(item: stack.item, count: stack.count))
        return .refused(.unwitnessed)
    }

    func reportContainerTheft(
        of stacks: [StolenStack], from _: ReferenceKey,
        owner _: ReferenceOwner?, by _: ReferenceKey
    ) -> CrimeOutcome {
        containerThefts.append(stacks)
        return .refused(.unwitnessed)
    }

    func reportPickUpTheft(
        of stack: (item: FormID, count: Int32), from reference: ReferenceKey,
        owner: ReferenceOwner?, by actor: ReferenceKey
    ) -> CrimeOutcome {
        reportTheft(of: stack, from: reference, owner: owner, by: actor)
    }

    func reportPickpocket(of _: ReferenceKey, by _: ReferenceKey) -> CrimeOutcome {
        .refused(.unwitnessed)
    }

    func reportWerewolfTransformation(by _: ReferenceKey) -> CrimeOutcome? {
        nil
    }

    func report(_: CrimeEvent) -> CrimeOutcome {
        .refused(.unwitnessed)
    }

    func crimeGold(of _: ReferenceKey) -> Int32 {
        0
    }

    func crimeGold(of _: ReferenceKey, violent _: Bool) -> Int32 {
        0
    }

    func modifyCrimeGold(by _: Int32, violent _: Bool, of _: ReferenceKey) -> Int32 {
        0
    }

    func setCrimeGold(_: Int32, violent _: Bool, of _: ReferenceKey) -> Int32 {
        0
    }
}
