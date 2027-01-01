// Writes decoded 4:2:0 pictures to an H.264 .mp4, so QuickTime can show them.

import AVFoundation

struct BinkPicture {
    /// Y, then the first and second colour plane (U and V), without padding.
    var planes: [[UInt8]]
}

final class MovieWriter {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let size: (width: Int, height: Int)
    private let rate: (numerator: Int, denominator: Int)
    private var frame = 0

    init(url: URL, size: (width: Int, height: Int), rate: (numerator: Int, denominator: Int)) throws {
        try? FileManager.default.removeItem(at: url)
        self.size = size
        self.rate = rate
        writer = try AVAssetWriter(url: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: size.width, AVVideoHeightKey: size.height
        ])
        adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String:
                    kCVPixelFormatType_420YpCbCr8Planar,
                kCVPixelBufferWidthKey as String: size.width,
                kCVPixelBufferHeightKey as String: size.height
            ]
        )
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ToolError(description: "movie") }
        writer.startSession(atSourceTime: .zero)
    }

    func append(_ picture: BinkPicture) throws {
        var made: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool,
              CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess,
              let buffer = made
        else { throw ToolError(description: "no pixel buffer") }
        CVPixelBufferLockBaseAddress(buffer, [])
        for (plane, bytes) in picture.planes.prefix(3).enumerated() {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { continue }
            let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            let width = plane == 0 ? size.width : (size.width + 1) / 2
            let height = plane == 0 ? size.height : (size.height + 1) / 2
            bytes.withUnsafeBytes { source in
                guard let start = source.baseAddress else { return }
                for row in 0 ..< height {
                    (base + row * stride).copyMemory(from: start + row * width, byteCount: width)
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        while !input.isReadyForMoreMediaData { usleep(1000) }
        let time = CMTime(value: CMTimeValue(frame * rate.denominator), timescale: CMTimeScale(rate.numerator))
        guard adaptor.append(buffer, withPresentationTime: time) else {
            throw writer.error ?? ToolError(description: "movie frame \(frame)")
        }
        frame += 1
    }

    func finish() throws {
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        if let error = writer.error { throw error }
    }
}
