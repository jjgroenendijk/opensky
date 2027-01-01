// The text of an object in the script log
// (docs/skyrim/scripting/papyrus-log.md#the-text-of-an-object).

@testable import OpenSkyFormatsESM
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusObjectTextTests {
    private static let item = ReferenceKey.generated(7)

    private static func world() throws -> (PapyrusWorldRuntime, ReferenceKey) {
        let fixture = try PapyrusNativeReferenceFixture.make(events: [])
        return (fixture.session.world, fixture.key)
    }

    private static func text(_ key: ReferenceKey, in world: PapyrusWorldRuntime) -> String {
        PapyrusWorldRuntime.ObjectText(world: world).text(of: world.objectHandle(for: key))
    }

    @Test func aReferenceMadeInPlayShowsItsFormID() throws {
        let (world, _) = try Self.world()
        #expect(Self.text(Self.item, in: world) == " (FF000007)")
    }

    @Test func aDeletedReferenceHasNoForm() throws {
        let (world, _) = try Self.world()
        world.objectTexts.isGone = { $0 == Self.item }
        #expect(Self.text(Self.item, in: world) == "<nullptr form> (FF000007)")
    }

    @Test func anItemNamesItsNumberAndItsContainer() throws {
        let (world, _) = try Self.world()
        world.objectTexts.itemHolder = { $0 == Self.item ? .player : nil }
        #expect(Self.text(Self.item, in: world) == "Item 7 in container  (00000014)")
        let holder = ReferenceKey.generated(8)
        world.objectTexts.itemHolder = { $0 == Self.item ? holder : nil }
        world.objectTexts.isGone = { $0 == holder }
        #expect(Self.text(Self.item, in: world) == "Item 7 in <nullptr container> (FF000008)")
    }

    @Test func aHandleOfNothingShowsItsNumber() throws {
        let (world, _) = try Self.world()
        let text = PapyrusWorldRuntime.ObjectText(world: world)
            .text(of: PapyrusObjectHandle(0xFFFF_FFFF_0000))
        #expect(text == "Unknown handle (0000FFFFFFFF0000)")
    }
}
