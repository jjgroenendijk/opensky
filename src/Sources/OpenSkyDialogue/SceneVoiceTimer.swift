// How long a scene line lasts: the length of each response's voice file, read off
// the main actor. A response with no voice file keeps the text estimate. The game
// waits for the voice file to end (<https://ck.uesp.net/wiki/Category:Scenes>).

public import Foundation
public import OpenSkyDialogueInterface
import OpenSkyFormatsAudio
public import OpenSkyFormatsESM
public import OpenSkyGameData

@MainActor
public final class SceneVoiceTimer {
    private let locator: VoiceLineLocator
    private let loader: AssetLoader<String, Float>

    public init(locator: VoiceLineLocator, loader: AssetLoader<String, Float>) {
        self.locator = locator
        self.loader = loader
    }

    /// Reads each `.fuz` through `read` on the shared load queue.
    public convenience init(
        locator: VoiceLineLocator,
        read: @escaping @Sendable (String) throws -> Data
    ) {
        self.init(locator: locator, loader: AssetLoader { path in
            try Self.seconds(fuzData: read(path))
        })
    }

    /// Seconds for the whole line, or nil while a voice file loads. `texts` holds
    /// one resolved text per response, for the responses with no voice file.
    public func duration(
        of info: TopicInfo, voiceType: String?, texts: [String?],
        speech: SpeechTimerSettings = .vanilla
    ) -> Float? {
        guard let voiceType else { return SceneCore.lineDuration(texts: texts, speech: speech) }
        let lines = locator.lines(info: info, voiceType: voiceType)
        guard !lines.isEmpty, lines.count == texts.count else {
            return SceneCore.lineDuration(texts: texts, speech: speech)
        }
        var total: Float = 0
        var isLoading = false
        for (line, text) in zip(lines, texts) {
            switch loader.state(of: line.path) {
            case .loading: isLoading = true
            case let .ready(seconds): total += seconds
            case .failed: total += SceneCore.lineDuration(texts: [text], speech: speech)
            }
        }
        return isLoading ? nil : total
    }

    /// The voice files' playing time of a line said by a speaker that is not an actor.
    public func nonActorDuration(
        of info: TopicInfo, voiceType: String?, speech: SpeechTimerSettings = .vanilla
    ) -> Float? {
        let lines = voiceType.map { locator.lines(info: info, voiceType: $0) } ?? []
        guard !lines.isEmpty else { return speech.nonActorLineSeconds(soundSeconds: nil) }
        var total: Float = 0
        var isLoading = false
        var hasFailed = false
        for line in lines {
            switch loader.state(of: line.path) {
            case .loading: isLoading = true
            case let .ready(seconds): total += seconds
            case .failed: hasFailed = true
            }
        }
        if isLoading {
            return nil
        }
        return speech.nonActorLineSeconds(soundSeconds: hasFailed ? nil : total)
    }

    /// Moves finished reads in. Call once per frame.
    public func drain() {
        _ = loader.drain()
    }

    /// The xWMA packet table's playing time (docs/skyrim/formats/fuz.md).
    nonisolated public static func seconds(fuzData: Data) throws -> Float {
        let audio = try FUZFile(data: fuzData).audio()
        guard let seconds = audio.declaredDuration else {
            throw FUZError.malformed("no dpds packet table to time the line by")
        }
        return Float(seconds)
    }
}
