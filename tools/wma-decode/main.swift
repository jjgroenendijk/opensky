// Decodes one .xwm or .fuz file to a 16-bit WAV file, or one .bik movie to an .mp4 and a
// .wav file, without FFmpeg. Build and run it with tools/wma-decode/run.sh.

import CryptoKit
import Foundation

struct ToolError: Error, CustomStringConvertible {
    let description: String
}

struct XWMAudio {
    let format: WMAStreamFormat
    let payload: Data

    /// Reads the RIFF chunks. A .fuz file holds a whole .xwm file after its lip data.
    init(file: Data) throws {
        var bytes = [UInt8](file)
        if bytes.starts(with: Array("FUZE".utf8)), bytes.count >= 12 {
            bytes = Array(bytes.dropFirst(12 + Self.number(bytes, at: 8, size: 4)))
        }
        guard bytes.count >= 12, bytes.starts(with: Array("RIFF".utf8)),
              bytes[8 ..< 12].elementsEqual("XWMA".utf8)
        else { throw ToolError(description: "not an .xwm or .fuz file") }
        var format: WMAStreamFormat?
        var payload: Data?
        var offset = 12
        while offset + 8 <= bytes.count {
            let size = Self.number(bytes, at: offset + 4, size: 4)
            let body = offset + 8
            let end = min(body + size, bytes.count)
            if bytes[offset ..< body - 4].elementsEqual("fmt ".utf8), end - body >= 16 {
                let tag = Self.number(bytes, at: body, size: 2)
                guard tag == 0x0161 else { throw ToolError(description: "format tag \(tag)") }
                format = WMAStreamFormat(
                    channelCount: Self.number(bytes, at: body + 2, size: 2),
                    sampleRate: Self.number(bytes, at: body + 4, size: 4),
                    blockAlign: Self.number(bytes, at: body + 12, size: 2),
                    bitRate: Self.number(bytes, at: body + 8, size: 4) * 8,
                    extraData: Data(bytes[min(body + 18, end) ..< end])
                )
            } else if bytes[offset ..< body - 4].elementsEqual("data".utf8) {
                payload = Data(bytes[body ..< end])
            }
            offset = body + size + size & 1
        }
        guard let format, let payload else {
            throw ToolError(description: "the fmt or data chunk is missing")
        }
        self.format = format
        self.payload = payload
    }

    private static func number(_ bytes: [UInt8], at offset: Int, size: Int) -> Int {
        (0 ..< size).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
    }

    func decode() throws -> [Float] {
        let decoder = try WMAStreamDecoder(format: format)
        var samples: [Float] = []
        for start in stride(from: 0, to: payload.count, by: format.blockAlign) {
            let end = min(start + format.blockAlign, payload.count)
            samples += try decoder.decode(packet: payload.subdata(in: start ..< end))
        }
        return samples + decoder.flush()
    }
}

func makeWAV(_ samples: [Float], channelCount: Int, sampleRate: Int) -> Data {
    var wav = Data()
    func add(_ value: Int, _ size: Int) {
        for index in 0 ..< size { wav.append(UInt8(value >> (8 * index) & 0xFF)) }
    }
    let frameSize = channelCount * 2
    wav.append(contentsOf: "RIFF".utf8)
    add(36 + samples.count * 2, 4)
    wav.append(contentsOf: "WAVEfmt ".utf8)
    add(16, 4)
    add(1, 2)
    add(channelCount, 2)
    add(sampleRate, 4)
    add(sampleRate * frameSize, 4)
    add(frameSize, 2)
    add(16, 2)
    wav.append(contentsOf: "data".utf8)
    add(samples.count * 2, 4)
    let values = samples.map {
        Int16(max(-32768, min(32767, ($0 * 32768).rounded(.toNearestOrEven)))).littleEndian
    }
    values.withUnsafeBytes { wav.append(contentsOf: $0) }
    return wav
}

/// Decodes every frame. `prints` gives the MD5 of each picture, as FFmpeg's framemd5 does.
func decodeMovie(_ file: BinkFile, to output: URL, prints: Bool) throws {
    let video = try BinkVideoDecoder(file: file)
    let audio = try file.tracks.first.map { try BinkAudioDecoder(track: $0) }
    let movie = try prints
        ? nil : MovieWriter(url: output, size: (file.width, file.height), rate: file.rate)
    var samples: [Float] = []
    var elapsed = 0.0
    for index in 0 ..< file.frameCount {
        let start = Date()
        let packets = try file.packets(ofFrame: index)
        if let audio { samples += try audio.decode(packets.audio[0]) }
        let picture = try video.decode(packets.video)
        elapsed += Date().timeIntervalSince(start)
        if prints {
            var hash = Insecure.MD5()
            for plane in picture.planes.prefix(3) { hash.update(data: plane) }
            print(hash.finalize().map { String(format: "%02x", $0) }.joined())
        }
        try movie?.append(picture)
    }
    try movie?.finish()
    if prints {
        try samples.withUnsafeBytes { try Data($0).write(to: output) }
        return
    }
    if let track = file.tracks.first {
        let sound = output.deletingPathExtension().appendingPathExtension("wav")
        try makeWAV(samples, channelCount: track.channelCount, sampleRate: track.sampleRate)
            .write(to: sound)
        print("[INFO] sound -> \(sound.path)")
    }
    print(String(
        format: "[INFO] %d frames of %d x %d decoded in %.2f s -> %@",
        file.frameCount, file.width, file.height, elapsed, output.path
    ))
}

func decodeSound(_ data: Data, to output: URL) throws {
    let audio = try XWMAudio(file: data)
    let start = Date()
    let samples = try audio.decode()
    let elapsed = Date().timeIntervalSince(start)
    let (channels, rate) = (audio.format.channelCount, audio.format.sampleRate)
    try makeWAV(samples, channelCount: channels, sampleRate: rate).write(to: output)
    print(String(
        format: "[INFO] %d ch, %d Hz, %.2f s of sound decoded in %.3f s -> %@",
        channels, rate, Double(samples.count / channels) / Double(rate), elapsed, output.path
    ))
}

let arguments = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("--") }
let options = Set(CommandLine.arguments.dropFirst().filter { $0.hasPrefix("--") })
guard let input = arguments.first, arguments.count <= 2, options.isSubset(of: ["--play", "--md5"])
else {
    print("usage: run.sh <file.xwm|file.fuz> [out.wav] [--play]")
    print("       run.sh <file.bik> [out.mp4] [--play]")
    print("       run.sh <file.bik> <out.f32> --md5    print picture hashes, write raw samples")
    exit(2)
}
do {
    let data = try Data(contentsOf: URL(fileURLWithPath: input))
    let isMovie = data.starts(with: Array("BIK".utf8))
    // Without a name, the result goes to the current folder: the install is read-only.
    let name = URL(fileURLWithPath: input).deletingPathExtension().lastPathComponent
    let output = URL(fileURLWithPath: arguments.count == 2
        ? arguments[1] : name + (isMovie ? ".mp4" : ".wav"))
    if isMovie {
        let file = try BinkFile(bytes: [UInt8](data))
        try decodeMovie(file, to: output, prints: options.contains("--md5"))
    } else {
        try decodeSound(data, to: output)
    }
    if options.contains("--play") {
        let player = isMovie ? "/usr/bin/open" : "/usr/bin/afplay"
        try Process.run(URL(fileURLWithPath: player), arguments: [output.path]).waitUntilExit()
    }
} catch {
    print("[ERROR] \(input): \(error)")
    exit(1)
}
