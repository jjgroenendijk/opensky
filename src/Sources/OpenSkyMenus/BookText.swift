// What the engine does to a book's text before `SetBookText`: each carriage return becomes a
// space, quotes inside a tag become single quotes, and each `<img src='img://...'>` path is
// lowercased with back slashes, then loaded for the movie. See docs/skyrim/ui/books.md#the-movie.

import Foundation

nonisolated public struct BookText: Equatable, Sendable {
    /// The text the movie gets.
    public let text: String
    /// Each `img://` picture the text names, as the `<img src>` now spells it, in order.
    public let pictures: [String]

    static let imagePrefix = "<img src='"
    static let pictureScheme = "img://"

    public init(_ text: String) {
        var scalars = String.UnicodeScalarView()
        var inTag = false
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\r": scalars.append(" ")
            case "\"" where inTag: scalars.append("'")
            default:
                if scalar == "<" {
                    inTag = true
                } else if scalar == ">" {
                    inTag = false
                }
                scalars.append(scalar)
            }
        }
        (self.text, pictures) = Self.lowercasingPictures(in: String(scalars))
    }

    /// The archive path of a picture name, such as `textures\interface\a.png`.
    public static func archivePath(of picture: String) -> String {
        String(picture.dropFirst(pictureScheme.count))
    }

    private static func lowercasingPictures(in text: String) -> (String, [String]) {
        var result = ""
        var pictures: [String] = []
        var rest = Substring(text)
        while let tag = rest.range(of: imagePrefix) {
            result += rest[..<tag.upperBound]
            rest = rest[tag.upperBound...]
            guard let close = rest.firstIndex(of: "'") else { break }
            var source = String(rest[..<close])
            if source.lowercased().hasPrefix(pictureScheme) {
                let path = source.dropFirst(pictureScheme.count)
                    .lowercased().replacingOccurrences(of: "/", with: "\\")
                source = String(source.prefix(pictureScheme.count)) + path
                pictures.append(source)
            }
            result += source
            rest = rest[close...]
        }
        return (result + rest, pictures)
    }
}
