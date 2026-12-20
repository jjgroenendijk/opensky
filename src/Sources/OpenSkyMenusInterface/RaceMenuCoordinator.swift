import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRendering

nonisolated public struct RaceMenuSnapshot: Equatable, Sendable {
    public let isLimited: Bool
    public let rows: [String]
    public let selectedIndex: Int
    public let lastResult: String?
    /// The player's face now: weight, the slider values that are not 0, parts, and tints.
    public let face: [String]
    public let movie: TitleMenuMovieSnapshot
    /// The head look's left-right and up-down values, -1 to 1, while the menu is open.
    public let headLook: SIMD2<Float>?
    /// Where Done stands: `question` while its message box is up, `name` while the name
    /// field waits, nil otherwise.
    public let doneStep: String?

    public init(
        isLimited: Bool,
        rows: [String],
        selectedIndex: Int,
        lastResult: String?,
        headLook: SIMD2<Float>? = nil,
        face: [String] = [],
        movie: TitleMenuMovieSnapshot = .init(),
        doneStep: String? = nil
    ) {
        self.doneStep = doneStep
        self.face = face
        self.headLook = headLook
        self.movie = movie
        self.isLimited = isLimited
        self.rows = rows
        self.selectedIndex = selectedIndex
        self.lastResult = lastResult
    }
}
