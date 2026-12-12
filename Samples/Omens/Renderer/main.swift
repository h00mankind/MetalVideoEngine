import CoreMedia
import Foundation
import Metal
import MetalVideoEngine
import OmensScene
import QuartzCore

let usage = """
    Usage: omens-gpu WIDTH START COUNT NEW.mp4|-|--probe
           omens-gpu --sound

    Render a silent 16:9 clip at 24 fps. Use a width from 64 to 4096 in steps of 32.
    START is the first frame (0 to 95). COUNT must fit in the 96-frame film.
    Use - to skip encoding or --probe with COUNT 1 to write BGRA pixels to stdout.
    --sound writes the full stereo score to stdout as 48 kHz interleaved float32 (f32le).
    """

func run() throws {
    let args = CommandLine.arguments
    if args.count == 2 {
        switch args[1] {
        case "--help", "-h":
            print(usage)
            return
        case "--sound":
            guard writeScore() != 0 else { throw MVEError.writerFailed("Cannot write score to stdout") }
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
    if args[4].hasSuffix(".mp4"), FileManager.default.fileExists(atPath: args[4]) {
        throw MVEError.writerFailed("Output already exists: \(args[4])")
    }
    let begin = CACurrentMediaTime()
    let height = width * 9 / 16
    let ctx = try MetalContext()
    let renderer = try Renderer(ctx: ctx, width: width, height: height)
    if args[4] == "--probe", count == 1 {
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
    let encoder: VideoEncoder?
    let scratch: MTLTexture?
    if args[4] == "-" {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        desc.storageMode = .private
        desc.usage = .shaderWrite
        scratch = ctx.device.makeTexture(descriptor: desc)
        encoder = nil
    } else {
        scratch = nil
        encoder = try VideoEncoder(url: URL(fileURLWithPath: args[4]), settings: .init(
            width: width, height: height, bitrate: max(4_000_000, width * height * 24), frameRate: 24))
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
