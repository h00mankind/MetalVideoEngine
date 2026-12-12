import CoreMedia
import Foundation
import Metal
import MetalVideoEngine
import OmensScene
import QuartzCore

let usage = """
    Usage: omens-gpu NEW.mp4
           omens-gpu WIDTH START COUNT NEW.mp4|-|--probe
           omens-gpu --sound

    Use NEW.mp4 alone to render all 96 frames at 1920x1080 and 24 fps with stereo sound.
    Use WIDTH START COUNT for a silent 16:9 clip. Choose a width from 64 to 4096 in steps of 32.
    START is the first frame (0 to 95). COUNT must fit in the 96-frame film.
    Use - to skip encoding or --probe with COUNT 1 to write BGRA pixels to stdout.
    --sound writes the full stereo score to stdout as 48 kHz interleaved float32 (f32le).
    """

func score() throws -> [Float] {
    let sampleCount = 96 * 48_000 / 24 * 2
    var samples = [Float](repeating: 0, count: sampleCount)
    guard makeScore(&samples, Int32(sampleCount)) != 0 else {
        throw MVEError.writerFailed("Unexpected score length")
    }
    return samples
}

func run() throws {
    let args = CommandLine.arguments
    if args.count == 2 {
        switch args[1] {
        case "--help", "-h":
            print(usage)
            return
        case "--sound":
            try FileHandle.standardOutput.write(contentsOf: score().withUnsafeBytes { Data($0) })
            return
        case let output where output.hasSuffix(".mp4"):
            try exportFilm(width: 1920, start: 0, count: 96, to: URL(fileURLWithPath: output), withSound: true)
            return
        default:
            break
        }
    }
    guard args.count == 5, let width = Int(args[1]), (64...4096).contains(width), width % 32 == 0,
          let start = Int(args[2]), (0..<96).contains(start),
          let count = Int(args[3]), count > 0, count <= 96 - start,
          args[4] == "-" || (args[4] == "--probe" && count == 1) ||
          args[4].hasSuffix(".mp4") else {
        throw MVEError.writerFailed(usage)
    }
    if args[4].hasSuffix(".mp4") {
        try exportFilm(width: width, start: start, count: count, to: URL(fileURLWithPath: args[4]), withSound: false)
    } else {
        try render(width: width, start: start, count: count, output: args[4], withSound: false)
    }
}

func requireNewFile(_ path: String) throws {
    if FileManager.default.fileExists(atPath: path) ||
       (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil {
        throw MVEError.writerFailed("Output already exists: \(path)")
    }
}

func exportFilm(width: Int, start: Int, count: Int, to output: URL, withSound: Bool) throws {
    try requireNewFile(output.path)
    // Keep the writer's scratch files together and publish only the completed movie.
    let folder = output.deletingLastPathComponent().appendingPathComponent(".omens.\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let movie = folder.appendingPathComponent("film.mp4")
    try render(width: width, start: start, count: count, output: movie.path, withSound: withSound)
    // Another process could have created the output while we rendered.
    guard renamex_np(movie.path, output.path, UInt32(RENAME_EXCL)) == 0 else {
        throw MVEError.writerFailed("Cannot publish \(output.path): \(String(cString: strerror(errno)))")
    }
}

func render(width: Int, start: Int, count: Int, output: String, withSound: Bool) throws {
    let begin = CACurrentMediaTime()
    let height = width * 9 / 16
    let ctx = try MetalContext()
    let renderer = try Renderer(ctx: ctx, width: width, height: height)
    if output == "--probe" {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        desc.storageMode = .shared
        desc.usage = .shaderWrite
        guard let target = ctx.device.makeTexture(descriptor: desc) else {
            throw MVEError.pipelineStateFailed("Probe allocation")
        }
        try renderer.render(frame: start, into: target)
        try renderer.finish()
        var pixels = Data(count: width * height * 4)
        pixels.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                            from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        FileHandle.standardOutput.write(pixels)
        return
    }
    let ready = CACurrentMediaTime()
    let encoder: (any AnyVideoSink)?
    let scratch: MTLTexture?
    if output == "-" {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        desc.storageMode = .private
        desc.usage = .shaderWrite
        scratch = ctx.device.makeTexture(descriptor: desc)
        encoder = nil
    } else {
        scratch = nil
        let url = URL(fileURLWithPath: output)
        let settings = VideoEncoder.Settings(
            width: width, height: height, bitrate: max(4_000_000, width * height * 24), frameRate: 24)
        if withSound {
            encoder = try MuxWriter(url: url, video: settings, interleavedStereo: score(),
                                    sampleRate: 48_000, bitrate: 224_000, title: "Three Omens - Aura")
        } else {
            encoder = try VideoEncoder(url: url, settings: settings)
        }
    }
    for i in 0..<count {
        try autoreleasepool {
            if let scratch {
                try renderer.render(frame: i + start, into: scratch)
            } else if let encoder, let buffer = encoder.dequeueBuffer(),
                      let target = ctx.texture(from: buffer, pixelFormat: .bgra8Unorm) {
                try renderer.render(frame: i + start, into: target) {
                    try encoder.append(buffer: buffer, pts: CMTime(value: Int64(i), timescale: 24))
                }
            } else {
                throw MVEError.pipelineStateFailed("Frame target allocation")
            }
        }
    }
    try renderer.finish()
    try encoder?.finish()
    let end = CACurrentMediaTime()
    let result: [String: Any] = [
        "device": ctx.device.name, "frames": count, "triangles": renderer.triangles,
        "gpuSeconds": renderer.gpuSeconds, "sceneSeconds": renderer.sceneSeconds,
        "setupSeconds": ready - begin, "wallSeconds": end - begin
    ]
    print(String(decoding: try JSONSerialization.data(withJSONObject: result), as: UTF8.self))
}

do { try run() } catch {
    FileHandle.standardError.write(Data("omens-gpu: \(error)\n".utf8))
    exit(1)
}
