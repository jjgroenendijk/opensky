// What the book menu asks of the 3D book: show it, turn its pages, and put it away.
// The app side loads the model and draws it. See docs/skyrim/ui/books.md#the-3d-book.

public import OpenSkyMenusInterface

public protocol BookModelPresenting: AnyObject {
    /// Starts loading `modelPath`, a path under `meshes\`, and opens the book once it is in.
    /// `start` is the turn and scale of a book read in the world; nil for a carried one.
    func open(modelPath: String, start: BookGlideStart?)
    /// Whether a page flip is running; the menu ignores turns, Accept, and Cancel until it ends.
    var isFlipping: Bool { get }
    /// Whether the book still glides in; the menu ignores Cancel until it is in place.
    var isOpening: Bool { get }
    /// The movie turned its pages: play the turn.
    func turned(forward: Bool)
    /// Plays the close and moves the book away; a book still loading goes at once.
    func close()
    /// Whether the book is loading or on screen; false once the close glide ends.
    var isPresent: Bool { get }
    /// Runs every frame while the menu is open.
    func tick(now: Double)
    var readout: BookModelReadout? { get }
}
