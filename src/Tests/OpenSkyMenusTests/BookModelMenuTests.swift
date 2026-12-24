// The book menu with a 3D book: the model opens with the menu, a page flip holds every key,
// and the menu closes once the book has glided away.

import OpenSkyFormatsESM
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct BookModelMenuTests {
    private final class FakeBookModel: BookModelPresenting {
        var opened: [String] = []
        var starts: [BookGlideStart?] = []
        var isFlipping = false
        var isOpening = false
        var turns: [Bool] = []
        var closes = 0
        var isPresent = false
        var ticks: [Double] = []
        var readout: BookModelReadout?

        func open(modelPath: String, start: BookGlideStart) {
            opened.append(modelPath)
            starts.append(start)
            isPresent = true
        }

        func turned(forward: Bool) {
            turns.append(forward)
        }

        func close() {
            closes += 1
        }

        func tick(now: Double) {
            ticks.append(now)
        }
    }

    /// The menu holds its world weakly, so the test keeps it.
    private let world = FakeMenuScreenWorld()

    private func menu(
        model: String?, isNote: Bool = false
    ) -> (BookMenuCoordinator, FakeBookModel) {
        world.books[FormID(0x10)] = BookContent(
            title: "Notes", text: "Hello", isNote: isNote, modelPath: model
        )
        let book = FakeBookModel()
        let menu = BookMenuCoordinator(
            menuMode: MenuModeController(),
            world: world,
            bookModel: book
        )
        return (menu, book)
    }

    @Test func aBookWithAModelOpensIt() {
        let (menu, book) = menu(model: "Clutter\\Books\\Book01.nif")
        #expect(menu.open(item: FormID(0x10)))
        #expect(book.opened == ["Clutter\\Books\\Book01.nif"])
        menu.tick(now: 2)
        #expect(book.ticks == [2])
        #expect(menu.bookModelReadout == nil)
        book.readout = BookModelReadout(
            modelPath: "book01.nif", phase: .open, isNote: false, isFlipping: false
        )
        #expect(menu.bookModelReadout?.phase == .open)
        #expect(menu.bookModelReadout?.posedBones == 0)
    }

    /// A record that says note, with a model of four page nodes, lays out as a book. The movie
    /// waits while the model loads, and a model that fails falls back to the record.
    @Test func theModelDecidesBookOrNote() {
        let (menu, book) = menu(model: "Clutter\\Books\\Book01.nif", isNote: true)
        #expect(menu.open(item: FormID(0x10)))
        book.readout = BookModelReadout(
            modelPath: "book01.nif", phase: .loading, isNote: false, isFlipping: false
        )
        #expect(menu.movieKind == nil)
        book.readout?.phase = .opening
        #expect(menu.movieKind == false)
        book.readout?.phase = .failed
        #expect(menu.movieKind == true)
        let (flat, _) = self.menu(model: nil, isNote: true)
        #expect(flat.open(item: FormID(0x10)))
        #expect(flat.movieKind == true)
    }

    @Test func aBookWithoutAModelLeavesItShut() {
        let (menu, book) = menu(model: nil)
        #expect(menu.open(item: FormID(0x10)))
        #expect(book.opened.isEmpty)
    }

    @Test func aPageFlipHoldsCancelUntilItEnds() {
        let (menu, book) = menu(model: "Clutter\\Books\\Book01.nif")
        #expect(menu.open(item: FormID(0x10)))
        book.isFlipping = true
        menu.route(.button(.cancel))
        #expect(menu.isOpen)
        book.isFlipping = false
        menu.route(.button(.cancel))
        #expect(book.closes == 1)
    }

    /// Cancel starts the close glide; the menu holds every key and closes when it ends.
    @Test func theMenuClosesOnceTheBookHasGlidedAway() {
        let (menu, book) = menu(model: "Clutter\\Books\\Book01.nif")
        #expect(menu.open(item: FormID(0x10)))
        menu.route(.button(.cancel))
        #expect(menu.isOpen)
        #expect(book.closes == 1)
        menu.route(.move(.right))
        #expect(book.turns.isEmpty)
        menu.tick(now: 3)
        #expect(menu.isOpen)
        book.isPresent = false
        menu.tick(now: 4)
        #expect(!menu.isOpen)
        #expect(book.ticks == [3, 4])
    }

    @Test func aBookThatIsNotShownClosesAtOnce() {
        let (menu, book) = menu(model: nil)
        #expect(menu.open(item: FormID(0x10)))
        menu.route(.button(.cancel))
        #expect(!menu.isOpen)
        #expect(book.closes > 0)
    }

    @Test func cancelWaitsForTheOpeningGlide() {
        let (menu, book) = menu(model: "Clutter\\Books\\Book01.nif")
        #expect(menu.open(item: FormID(0x10)))
        book.isOpening = true
        menu.route(.button(.cancel))
        #expect(book.closes == 0)
        book.isOpening = false
        menu.route(.button(.cancel))
        #expect(book.closes == 1)
    }

    @Test func aTurnWithoutTheMovieMovesTheTextPanelOnly() {
        let (menu, book) = menu(model: "Clutter\\Books\\Book01.nif")
        #expect(menu.open(item: FormID(0x10)))
        menu.route(.move(.right))
        #expect(book.turns.isEmpty)
    }

    /// A book read where it lies glides from its own turn and size.
    @Test func aPlacedBookHandsItsTurnToTheModel() {
        let (menu, book) = menu(model: "Clutter\\Books\\Book01.nif")
        let start = BookGlideStart.placed(rotation: [0, 0, 1], scale: 2)
        #expect(menu.open(
            item: FormID(0x10), takeOffer: BookTakeOffer(isTheft: false) {}, start: start
        ))
        #expect(book.starts == [start])
    }
}
