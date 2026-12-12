import AVFoundation
import MetalVideoEngine
import XCTest

final class MuxWriterTests: XCTestCase {
    private let settings = VideoEncoder.Settings(width: 128, height: 72, bitrate: 500_000, frameRate: 24)

    func testInvalidStereoInputFailsBeforeCreatingOutput() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        for (samples, rate) in [([Float](), 48_000.0), ([0], 48_000), ([0, .nan], 48_000),
                                ([0, 0], 0), ([0, 0], .infinity)] {
            XCTAssertThrowsError(try MuxWriter(url: url, video: settings, interleavedStereo: samples,
                                              sampleRate: rate, bitrate: 224_000))
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        }
    }

    func testStereoPCMAndNarrationExports() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let audio = folder.appendingPathComponent("score.mp4")
        let movie = folder.appendingPathComponent("job.mp4")
        // Cross the one-second chunk boundary with 6 more frames.
        let pcm = (0..<60_000).flatMap { i -> [Float] in
            let value = sin(Float(i) * 0.1) * 0.2
            return [value, -value]
        }
        try writeFrames(MuxWriter(url: audio, video: settings, interleavedStereo: pcm,
                                  sampleRate: 48_000, bitrate: 224_000))
        let narration = AudioMix.Spec(narrationURL: audio)
        let mix = try AudioMix.mix(spec: narration)
        try writeFrames(MuxWriter(url: movie, video: settings, audio: narration))
        for (url, rate, frames) in [(audio, 48_000.0, 60_000), (movie, 44_100.0, mix.samples.count / 2)] {
            let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: .audio)
            let track = try XCTUnwrap(tracks.first)
            let formats = try await track.load(.formatDescriptions)
            let format = try XCTUnwrap(formats.first)
            XCTAssertEqual(format.mediaSubType.rawValue, kAudioFormatMPEG4AAC)
            let desc = try XCTUnwrap(format.audioStreamBasicDescription)
            XCTAssertEqual(desc.mChannelsPerFrame, 2)
            XCTAssertEqual(desc.mSampleRate, rate)
            let range = try await track.load(.timeRange)
            XCTAssertEqual(range.start.seconds, 0)
            XCTAssertEqual(range.duration.seconds, Double(frames) / rate, accuracy: 1 / rate)
        }
    }

    private func writeFrames(_ writer: MuxWriter) throws {
        let buffer = try XCTUnwrap(writer.dequeueBuffer())
        for frame in 0..<30 {
            try writer.append(buffer: buffer, pts: CMTime(value: Int64(frame), timescale: 24))
        }
        try writer.finish()
    }
}
