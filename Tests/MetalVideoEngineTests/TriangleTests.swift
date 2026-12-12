import Metal
import simd
import XCTest
import MetalVideoEngine

final class TriangleTests: XCTestCase {
    private func context() throws -> MetalContext {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal device required") }
        return try MetalContext()
    }

    func testVisibilityAndShadowChooseDifferentSurfaces() throws {
        try checkVisibility(format: .full)
    }

    func testCompactVisibilityScissorPreservesShadowAndWeights() throws {
        try checkVisibility(format: .compact)
    }

    func testEmptyScissorClearsCameraAndStillDrawsShadow() throws {
        try checkVisibility(format: .compact, empty: true)
    }

    private func checkVisibility(format: TriangleRasterizer.VisibilityFormat, empty: Bool = false) throws {
        let ctx = try context()
        let renderer = try TriangleRasterizer(ctx: ctx, width: 8, height: 8, shadowSize: 8, visibilityFormat: format)
        let clip = MTLScissorRect(x: empty ? 8 : 4, y: 0, width: 12, height: 8)
        var data = [Float]()
        for z: Float in [0.75, 0.25] {
            for (x, y): (Float, Float) in [(-1, -1), (1, -1), (0, 1)] {
                data += [x, y, z, 1, 1, 1, 0, 0, 0, 0, 0, 1]
            }
        }
        let indices: [UInt32] = [0, 1, 2, 1, 3, 4, 5, 0]
        let vertices = try XCTUnwrap(ctx.device.makeBuffer(bytes: data, length: data.count * 4))
        let faces = try XCTUnwrap(ctx.device.makeBuffer(bytes: indices, length: indices.count * 4))
        XCTAssertThrowsError(try TriangleMesh(vertices: vertices, faces: faces, faceCount: 3))
        let mesh = try TriangleMesh(vertices: vertices, faces: faces, faceCount: 2)
        let cmd = try XCTUnwrap(ctx.queue.makeCommandBuffer())
        try renderer.encode(in: cmd, mesh: mesh, worldToClip: matrix_identity_float4x4,
                            worldToShadow: matrix_identity_float4x4, nonCasters: 1 << 1,
                            scissor: format == .compact ? clip : nil)
        let blit = try XCTUnwrap(cmd.makeBlitCommandEncoder())
        func readback(_ src: MTLTexture) throws -> MTLBuffer {
            let result = try XCTUnwrap(ctx.device.makeBuffer(length: 256 * 8, options: .storageModeShared))
            blit.copy(from: src, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
                      sourceSize: MTLSize(width: 8, height: 8, depth: 1), to: result,
                      destinationOffset: 0, destinationBytesPerRow: 256, destinationBytesPerImage: 256 * 8)
            return result
        }
        let hit = try readback(renderer.visibility)
        let shadow = try readback(renderer.shadow)
        let depth = format == .compact ? try readback(renderer.depth) : nil
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        XCTAssertEqual(cmd.status, .completed)
        let shadows = shadow.contents().assumingMemoryBound(to: Float.self)
        XCTAssertEqual(shadows[4 * 64 + 4], 0.25)
        XCTAssertEqual(shadows[4 * 64 + 3], 0.25)
        if let depth {
            let packed = hit.contents().assumingMemoryBound(to: SIMD2<UInt32>.self)
            XCTAssertEqual(packed[4 * 32 + 3], .zero)
            let center = packed[4 * 32 + 4]
            let z = depth.contents().assumingMemoryBound(to: Float.self)
            XCTAssertEqual(z[4 * 64 + 3], 0)
            if empty {
                XCTAssertEqual(center, .zero)
                XCTAssertEqual(z[4 * 64 + 4], 0)
                return
            }
            XCTAssertEqual(center.x, (1 << 25) | 1)
            XCTAssertEqual(Float(center.y & 65535) / 65535, 0.34375, accuracy: 0.00001)
            XCTAssertEqual(Float(center.y >> 16) / 65535, 0.4375, accuracy: 0.00001)
            XCTAssertEqual(z[4 * 64 + 4], 0.75)
            return
        }
        let samples = hit.contents().assumingMemoryBound(to: SIMD4<Float>.self)
        XCTAssertEqual(samples[0], .zero)
        let center = samples[4 * 16 + 4]
        XCTAssertEqual(center.w, 1)
        XCTAssertEqual(center.x, 1, accuracy: 0.0001)
        XCTAssertEqual(center.y, 0.34375, accuracy: 0.0001)
        XCTAssertEqual(center.z, 0.4375, accuracy: 0.0001)
    }

    func testGeneratedColorGradePreservesAlphaAndChannelOrder() throws {
        let ctx = try context()
        let graph = try FilterGraph(ctx: ctx)
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = .shared
        let src = try XCTUnwrap(ctx.device.makeTexture(descriptor: desc))
        desc.pixelFormat = .bgra8Unorm
        let dst = try XCTUnwrap(ctx.device.makeTexture(descriptor: desc))
        let pixel: [UInt8] = [12, 80, 160, 99]
        let rect = MTLRegionMake2D(0, 0, 1, 1)
        src.replace(region: rect, mipmapLevel: 0, withBytes: pixel, bytesPerRow: 4)
        var grade = FilterGraph.GradeParams()
        grade.brightness = 32 / 255
        let cmd = try XCTUnwrap(ctx.queue.makeCommandBuffer())
        XCTAssertThrowsError(try graph.encodeColor(in: cmd, src: src, dst: src, grade: grade))
        try graph.encodeColor(in: cmd, src: src, dst: dst, grade: grade)
        cmd.commit()
        cmd.waitUntilCompleted()
        XCTAssertEqual(cmd.status, .completed)
        var output = [UInt8](repeating: 0, count: 4)
        dst.getBytes(&output, bytesPerRow: 4, from: rect, mipmapLevel: 0)
        XCTAssertEqual(output, [192, 112, 44, 99])
    }
}
