import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A folder of image and video files that is removed when the test that made it is over.
final class TestImages {
    let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    func write(_ name: String, width: Int, height: Int) throws -> URL {
        try writeImage(name, as: .png, width: width, height: height) { context in
            context.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// Writes a picture in the format that its name says, with enough in it that half of the file is
    /// still the start of a picture.
    @discardableResult
    func writePicture(_ name: String, width: Int, height: Int) throws -> URL {
        guard let type = UTType(filenameExtension: (name as NSString).pathExtension) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return try writeImage(name, as: type, width: width, height: height) { context in
            var random = SeededGenerator(state: 1)
            for y in stride(from: 0, to: height, by: 4) {
                for x in stride(from: 0, to: width, by: 4) {
                    context.setFillColor(gray: .random(in: 0...1, using: &random), alpha: 1)
                    context.fill(CGRect(x: x, y: y, width: 4, height: 4))
                }
            }
        }
    }

    private func writeImage(
        _ name: String, as type: UTType, width: Int, height: Int, draw: (CGContext) -> Void
    ) throws -> URL {
        let url = directory.appendingPathComponent(name)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw CocoaError(.fileWriteUnknown) }
        draw(context)
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    /// Loses the second half of a file, as an interrupted copy does.
    func cutShort(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        try data.prefix(data.count / 2).write(to: url)
    }

    /// Writes a second of silence with no picture to it.
    func writeSound(_ name: String) throws {
        let sound = directory.appendingPathComponent("sound.m4a")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1]
        do {
            let file = try AVAudioFile(forWriting: sound, settings: settings)
            guard let silence = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 44100) else {
                throw CocoaError(.fileWriteUnknown)
            }
            silence.frameLength = silence.frameCapacity
            try file.write(from: silence)
        }
        try FileManager.default.moveItem(at: sound, to: directory.appendingPathComponent(name))
    }

    /// Writes a video of a single frame.
    @discardableResult
    func writeVideo(_ name: String, width: Int, height: Int) async throws -> URL {
        let url = directory.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        var frame: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &frame)
        guard writer.startWriting(), let frame else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        guard frames.append(frame, withPresentationTime: .zero) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }
}
