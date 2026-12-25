// The book menu: a book or note opens on its text, from the inventory or where it lies.
// Reading a skill book or a spell tome takes effect when it opens. See docs/skyrim/ui/books.md.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyFormatsSWF
public import OpenSkyInventoryInterface
public import OpenSkyMenusInterface

/// One book's text, ready for the movie.
nonisolated public struct BookContent: Equatable, Sendable {
    public var title: String
    /// The record's text, with the game's HTML tags.
    public var text: String
    public var isNote: Bool
    /// `BOOK` `DATA` flag `0x02` clear: a book read where it lies can be taken.
    public var canBeTaken: Bool
    /// The model of the `STAT` the record's `INAM` names, under `meshes\`; nil draws the
    /// movie flat.
    public var modelPath: String?

    public init(
        title: String, text: String, isNote: Bool, canBeTaken: Bool = true,
        modelPath: String? = nil
    ) {
        self.title = title
        self.text = text
        self.isNote = isNote
        self.canBeTaken = canBeTaken
        self.modelPath = modelPath
    }
}

/// What the book menu needs from the app.
public protocol BookMenuWorld: MenuScreenWorld {
    func bookContent(_ item: FormID) -> BookContent?
    /// Applies what reading teaches; the notice to show, or nil when it teaches nothing.
    func readBook(_ item: FormID) -> String?
    /// Teaches a spell tome's spell and takes a tome of a new spell from `holder`. False
    /// for a book that teaches no spell.
    func readTome(_ item: FormID, from holder: InventoryHolder) -> Bool
    /// The books and notes the player carries.
    var carriedBooks: [FormID] { get }
    /// The book opened: Papyrus `OnRead` on the placed `reference`, or on the item.
    func noteBookRead(_ item: FormID, reference: FormID?)
}

extension BookMenuWorld {
    public func noteBookRead(_: FormID, reference _: FormID?) {}
}

public final class BookMenuCoordinator: MenuScreen<Never> {
    public static let identifier: MenuIdentifier = "Book Menu"
    static let hint = "A/D: turn page   Tab or Esc: close"

    public private(set) var content: BookContent?
    /// The first line the text panel shows.
    public private(set) var panelLine = 0
    public private(set) var takeOffer: BookTakeOffer?
    /// `bookmenu.swf`, the button bar over the pages.
    public let bar: MenuMovieOverlay
    private weak var world: (any BookMenuWorld)?
    /// The 3D book; nil draws the movie flat.
    public let bookModel: (any BookModelPresenting)?
    /// Loads the pictures a book's text names; nil leaves them out.
    private let pictures: BookPictures?
    /// Fills in the quest text tokens of a book's text. Nil keeps the text as written.
    private let questText: ((String, BookTextSource) -> String)?
    /// The text whose movie waits for its pictures.
    private var waitingText: BookText?
    /// Cancel started the close glide; the menu closes once the book is gone.
    private var isClosingModel = false
    /// Whether the movie lays out one page a spread, fixed when it starts.
    private var movieIsNote = false

    public init(
        menuMode: MenuModeController,
        movies: (any MenuMovieLoading)? = nil,
        hud: (any MenuLayerOwner)? = nil,
        world: (any BookMenuWorld)? = nil,
        bookModel: (any BookModelPresenting)? = nil,
        pictures: BookPictures? = nil,
        questText: ((String, BookTextSource) -> String)? = nil
    ) {
        self.world = world
        self.bookModel = bookModel
        self.pictures = pictures
        self.questText = questText
        bar = MenuMovieOverlay(movies: movies) { [weak world] in world?.renderer }
        super.init(
            identifier: Self.identifier, movieReadsKeys: false, menuMode: menuMode,
            layer: (movies, hud), world: world
        )
    }

    @discardableResult
    public func open(
        item: FormID, takeOffer: BookTakeOffer? = nil, copy: ItemCopy? = nil,
        start: BookGlideStart = .noPreview
    ) -> Bool {
        guard !isOpen else { return false }
        guard let content = world?.bookContent(item) else {
            lastResult = "Not opened: \(item) is not a book"
            return false
        }
        self.content = content
        self.takeOffer = takeOffer
        panelLine = 0
        if let notice = world?.readBook(item) {
            notify(notice)
        }
        world?.noteBookRead(item, reference: takeOffer?.reference)
        lastResult = "Reading: \(content.title)"
        if let path = content.modelPath, let model = bookModel {
            model.open(modelPath: path, start: start)
        }
        openScreen()
        movie.session.takeLayer()
        let source = BookTextSource(item: item, reference: takeOffer?.reference, copy: copy)
        waitingText = BookText(questText?(content.text, source) ?? content.text)
        startMovieOnceThePicturesAreIn()
        let button = takeButton
        bar.start(
            path: BookMenuBarMovieBridge.moviePath,
            prepare: BookMenuBarMovieBridge.prepare(runtime:)
        ) { BookMenuBarMovieBridge.activate(runtime: $0, take: button) }
        return true
    }

    public func readTome(_ item: FormID, from holder: InventoryHolder) -> Bool {
        guard let world, world.readTome(item, from: holder) else { return false }
        world.noteBookRead(item, reference: nil)
        return true
    }

    public func isBook(_ item: FormID) -> Bool {
        world?.bookContent(item) != nil
    }

    /// Opens the first carried book.
    @discardableResult
    func openFirstCarried() -> Bool {
        guard let item = world?.carriedBooks.first else {
            lastResult = "Not opened: no book carried"
            return false
        }
        return open(item: item)
    }

    override func handleKey(_ event: MenuInputEvent) {
        // A running page flip or the close glide holds every input, as in the game.
        guard bookModel?.isFlipping != true, !isClosingModel else { return }
        switch event {
        case .move(.left), .move(.up): turn(forward: false)
        case .move(.right), .move(.down): turn(forward: true)
        case .button(.accept): take()
        case .button(.cancel):
            guard bookModel?.isOpening != true else { return }
            closeBook()
        default: return
        }
    }

    public var takeButton: BookTakeButton {
        guard let takeOffer, content?.canBeTaken != false else { return .hidden }
        return takeOffer.isTheft ? .steal : .take
    }

    override public func tick(now: Double) {
        super.tick(now: now)
        bar.tick(now: now)
        startMovieOnceThePicturesAreIn()
        bookModel?.tick(now: now)
        if isClosingModel, bookModel?.isPresent != true {
            isClosingModel = false
            close()
        }
    }

    /// The 3D book's state; nil without one.
    public var bookModelReadout: BookModelReadout? {
        bookModel?.readout
    }

    /// Takes a book read where it lies, then closes; a carried book only closes.
    private func take() {
        if let takeOffer, takeButton != .hidden, let title = content?.title {
            takeOffer.take()
            lastResult = "\(takeOffer.isTheft ? "Stole" : "Took"): \(title)"
        }
        closeBook()
    }

    private func turn(forward: Bool) {
        let isNote = movieIsNote
        if movie.isLoaded {
            var turned = false
            movie.publish {
                turned = BookMenuMovieBridge.turnPage(forward: forward, isNote: isNote, runtime: $0)
            }
            if turned {
                bookModel?.turned(forward: forward)
            }
            return
        }
        let step = forward ? MenuTextPanel.shownLines : -MenuTextPanel.shownLines
        panelLine = max(0, min(panelLine + step, max(0, panelLines.count - 1)))
    }

    /// Lets the movie end its page animation and the book glide away before the menu
    /// closes, as the game does.
    private func closeBook() {
        if movie.isLoaded {
            movie.publish(BookMenuMovieBridge.prepareForClose(runtime:))
        }
        bookModel?.close()
        if bookModel?.isPresent == true {
            isClosingModel = true
        } else {
            close()
        }
    }

    /// The movie waits for the pictures, and for the model, which decides book or note.
    private func startMovieOnceThePicturesAreIn() {
        guard
            let text = waitingText, pictures?.isReady(text.pictures) != false,
            let isNote = movieKind else { return }
        waitingText = nil
        movieIsNote = isNote
        startMovie(
            path: BookMenuMovieBridge.moviePath,
            adaptScene: { [pictures] in pictures?.adding(text.pictures, to: $0) ?? $0 },
            activate: { BookMenuMovieBridge.activate(runtime: $0, text: text.text, isNote: isNote) }
        )
    }

    /// The model's page nodes decide book or note; the record's type byte only without a
    /// model. Nil while the model loads.
    var movieKind: Bool? {
        guard content?.modelPath != nil, let readout = bookModel?.readout else {
            return content?.isNote ?? false
        }
        switch readout.phase {
        case .loading: return nil
        case .failed: return content?.isNote ?? false
        case .opening, .open, .closing: return readout.isNote
        }
    }

    override func didClose() {
        movieIsNote = false
        waitingText = nil
        isClosingModel = false
        bookModel?.close()
        bar.stop()
        content = nil
        takeOffer = nil
    }

    private var panelLines: [String] {
        SWFEditText.stripHTML(content?.text ?? "")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }

    override var panel: MenuTextPanel {
        let lines = panelLines
        let shown = lines.dropFirst(panelLine).prefix(MenuTextPanel.shownLines)
        let hint = switch takeButton {
        case .hidden: Self.hint
        case .take: "E: take   \(Self.hint)"
        case .steal: "E: steal   \(Self.hint)"
        }
        return MenuTextPanel(title: content?.title ?? "", lines: Array(shown), hint: hint)
    }
}
