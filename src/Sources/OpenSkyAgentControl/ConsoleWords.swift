// Splits one typed console line into words, as a shell does: spaces separate words,
// and single or double quotes keep spaces inside one word. See docs/opensky/tools/game-console.md.

import Foundation

nonisolated public enum ConsoleWords {
    /// `debug teleport --cell "Riverwood"` gives four words. An open quote is an error.
    public static func split(_ line: String) throws(AgentFailure) -> [String] {
        var words: [String] = []
        var word = ""
        var inWord = false
        var quote: Character?
        var escaped = false
        for character in line {
            if escaped {
                word.append(character)
                escaped = false
                continue
            }
            if character == "\\", quote != "'" {
                escaped = true
                inWord = true
                continue
            }
            if let open = quote {
                if character == open {
                    quote = nil
                } else {
                    word.append(character)
                }
                continue
            }
            if character == "\"" || character == "'" {
                quote = character
                inWord = true
            } else if character.isWhitespace {
                if inWord {
                    words.append(word)
                }
                word = ""
                inWord = false
            } else {
                word.append(character)
                inWord = true
            }
        }
        guard quote == nil else {
            throw AgentFailure(.invalidArgument, "the line has an open quote")
        }
        if inWord || escaped {
            words.append(word)
        }
        return words
    }

    /// The words joined back into a line that splits to the same words.
    public static func join(_ words: [String]) -> String {
        words.map { word in
            guard word.isEmpty || word.contains(where: { $0.isWhitespace || "\"'\\".contains($0) })
            else { return word }
            return "\"" + word.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }.joined(separator: " ")
    }
}
