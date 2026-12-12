import QuartzCore
import Foundation
import Metal
import MetalVideoEngine
import OmensScene

final class Renderer {
    private let sources: [PanelSource]
    let ctx: MetalContext
    let raster: TriangleRasterizer
    let plate, sparks, light, scratch: MTLTexture
    let marks: MTLBuffer
    let sprites: MTLRenderPipelineState
    let contours, shadePanel, effectsAll, blur, diffuseAndHighlights, diffuseAndPrint: MTLComputePipelineState
    private var lastGPUEnd = 0.0
    private(set) var gpuSeconds = 0.0
    private(set) var sceneSeconds = 0.0
    private(set) var triangles = 0

    init(ctx: MetalContext, width: Int, height: Int) throws {
        self.ctx = ctx
        sources = try (0..<3).map { try PanelSource(index: $0) }
        raster = try TriangleRasterizer(ctx: ctx, width: width * 2, height: height * 2,
                                        shadowSize: max(672, min(1536, width * 3 / 2)),
                                        visibilityFormat: .compact)
        func texture(_ w: Int, _ h: Int, render: Bool = false) throws -> MTLTexture {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
            desc.storageMode = .private
            desc.usage = render ? [.renderTarget, .shaderRead] : [.shaderRead, .shaderWrite]
            guard let result = ctx.device.makeTexture(descriptor: desc) else {
                throw MVEError.pipelineStateFailed("Plate allocation")
            }
            return result
        }
        plate = try texture(width, height)
        sparks = try texture(width, height, render: true)
        light = try texture((width + 3) / 4, (height + 3) / 4)
        scratch = try texture((width + 3) / 4, (height + 3) / 4)
        guard let marks = ctx.device.makeBuffer(length: width * height * 4, options: .storageModePrivate) else {
            throw MVEError.pipelineStateFailed("Contour allocation")
        }
        self.marks = marks
        let source = try ["Surface", "Paint", "Effects", "Resolve", "Print"].map { name in
            guard let url = Bundle.module.url(forResource: name, withExtension: "metal", subdirectory: "Shaders") else {
                throw MVEError.missingFunction(name)
            }
            return try String(contentsOf: url, encoding: .utf8)
        }.joined(separator: "\n")
        let options = MTLCompileOptions()
        if #available(macOS 15, *) { options.mathMode = .fast }
        else { options.fastMathEnabled = true }
        let library = try ctx.device.makeLibrary(source: source, options: options)
        func pipeline(_ name: String) throws -> MTLComputePipelineState {
            guard let fn = library.makeFunction(name: name) else { throw MVEError.missingFunction(name) }
            return try ctx.device.makeComputePipelineState(function: fn)
        }
        contours = try pipeline("contours")
        shadePanel = try pipeline("shadePanel")
        effectsAll = try pipeline("effectsAllPanels")
        blur = try pipeline("blur")
        diffuseAndHighlights = try pipeline("diffuseAndHighlights")
        diffuseAndPrint = try pipeline("diffuseAndPrint")
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "sparkVertex")
        desc.fragmentFunction = library.makeFunction(name: "sparkColor")
        let color = desc.colorAttachments[0]!
        color.pixelFormat = .rgba16Float
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .one
        sprites = try ctx.device.makeRenderPipelineState(descriptor: desc)
    }

    // Use the extrema of gutters() in Effects.metal. All three panels share the same reveal.
    private func panelXBounds(panel: Int, reveal: Float, pad: Int) -> (Int, Int) {
        let w = plate.width, h = plate.height
        let base: Float = 0.283 + 0.093 * (1 - reveal)
        let leftMin = -base - 0.115 * 0.5
        let leftMax = -base + 0.115 * 0.5
        let rightMin = base - 0.098 * 0.5
        let rightMax = base + 0.098 * 0.5
        func uToX(_ u: Float) -> Float { u * Float(h) + 0.5 * Float(w) }
        switch panel {
        case 0:
            return (0, min(w, Int(ceil(uToX(leftMax))) + pad))
        case 1:
            return (max(0, Int(floor(uToX(leftMin))) - pad),
                    min(w, Int(ceil(uToX(rightMax))) + pad))
        default:
            return (max(0, Int(floor(uToX(rightMin))) - pad), w)
        }
    }

    private func drawSparks(_ cmd: MTLCommandBuffer, scene: Scene, scissor: MTLScissorRect) throws {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = sparks
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = cmd.makeRenderCommandEncoder(descriptor: pass) else {
            throw MVEError.pipelineStateFailed("Spark encoder")
        }
        defer { encoder.endEncoding() }
        guard scene.sparkCount > 0, scissor.width > 0, scissor.height > 0 else { return }
        encoder.setScissorRect(scissor)
        var size = SIMD2<Float>(Float(plate.width), Float(plate.height))
        var panel = scene.panel
        let bytes = Int(scene.sparkCount) * MemoryLayout<Spark>.stride
        encoder.setRenderPipelineState(sprites)
        encoder.setVertexBytes(scene.sparks, length: bytes, index: 0)
        encoder.setVertexBytes(&size, length: 8, index: 1)
        encoder.setFragmentBytes(scene.sparks, length: bytes, index: 0)
        encoder.setFragmentBytes(&panel, length: MemoryLayout<Panel>.stride, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                               instanceCount: Int(scene.sparkCount))
    }

    private struct PendingFrame {
        let meshes: [TriangleMesh]
        let commands: MTLCommandBuffer
        let deliver: () throws -> Void
    }

    private var pending: [PendingFrame] = []

    private func completeOldest() throws -> [TriangleMesh] {
        let frame = pending.removeFirst()
        let cmd = frame.commands
        cmd.waitUntilCompleted()
        guard cmd.status == .completed else {
            throw MVEError.pipelineStateFailed(cmd.error?.localizedDescription ?? "GPU frame failed")
        }
        // Command buffer timestamps can overlap on the same queue.
        gpuSeconds += max(0, cmd.gpuEndTime - max(lastGPUEnd, cmd.gpuStartTime))
        lastGPUEnd = max(lastGPUEnd, cmd.gpuEndTime)
        try frame.deliver()
        return frame.meshes
    }

    func finish() throws {
        while !pending.isEmpty { _ = try completeOldest() }
    }

    func render(frame: Int, into target: MTLTexture,
                deliver: @escaping () throws -> Void = {}) throws {
        let reusable = pending.count == 2 ? try completeOldest() : []
        guard let cmd = ctx.queue.makeCommandBuffer() else { throw MVEError.commandQueueFailed }
        let w = plate.width, h = plate.height
        // Maximum stroke radius is 2.13 × 0.5 × 1.11 at width 1024. Allow two more pixels for coverage.
        let strokePadPlate = Int(ceil(1.183 * Float(w) / 1024.0)) + 2
        struct PanelSlice {
            var x: Int32
            var invNear: Float
        }
        func compute<T>(_ pipeline: MTLComputePipelineState, _ textures: [MTLTexture],
                        _ params: T, over dst: MTLTexture, mesh: TriangleMesh? = nil,
                        columns: Range<Int>? = nil, invNear: Float = 0, fullGroups: Bool = false) throws {
            guard let enc = cmd.makeComputeCommandEncoder() else { throw MVEError.commandQueueFailed }
            enc.setComputePipelineState(pipeline)
            for (i, texture) in textures.enumerated() { enc.setTexture(texture, index: i) }
            withUnsafeBytes(of: params) { enc.setBytes($0.baseAddress!, length: $0.count, index: 0) }
            if let mesh {
                enc.setBuffer(mesh.vertices, offset: 0, index: 1)
                enc.setBuffer(mesh.faces, offset: 0, index: 2)
                enc.setBuffer(marks, offset: 0, index: 3)
            }
            let group = MTLSize(width: 16, height: 16, depth: 1)
            if let columns {
                var slice = PanelSlice(x: Int32(columns.lowerBound), invNear: invNear)
                enc.setBytes(&slice, length: MemoryLayout<PanelSlice>.stride, index: 4)
            }
            if fullGroups {
                // The highlight reduction needs all 256 threads at the barrier, including on partial tiles.
                let groups = MTLSize(width: (dst.width + 15) / 16, height: (dst.height + 15) / 16, depth: 1)
                enc.dispatchThreadgroups(groups, threadsPerThreadgroup: group)
            } else {
                let height = dst.height - (pipeline === contours ? 1 : 0)
                let grid = MTLSize(width: columns?.count ?? dst.width, height: height, depth: 1)
                enc.dispatchThreads(grid, threadsPerThreadgroup: group)
            }
            enc.endEncoding()
        }

        guard let clear = cmd.makeBlitCommandEncoder() else { throw MVEError.commandQueueFailed }
        clear.fill(buffer: marks, range: 0..<marks.length, value: 0)
        clear.endEncoding()

        let start = CACurrentMediaTime()
        let sources = self.sources, device = ctx.device, shadowSize = raster.shadow.width
        DispatchQueue.concurrentPerform(iterations: sources.count) { i in
            sources[i].prepare(device: device, width: w, height: h, shadowSize: shadowSize,
                               frame: frame, reusing: reusable.isEmpty ? nil : reusable[i])
        }
        let meshes = try sources.map { try $0.mesh() }
        sceneSeconds += CACurrentMediaTime() - start

        struct AllPanels {
            let p0, p1, p2: Panel
            var glowThreshold: Float = 262
            var pad0: Float = 0, pad1: Float = 0, pad2: Float = 0
        }
        struct DiffuseHighlightsParams {
            var strength: Float
            var threshold: Float
        }
        struct PrintParams {
            var panel: Panel
            var glowStrength: Float
            var pad0: Float = 0, pad1: Float = 0, pad2: Float = 0
        }
        let panels = AllPanels(p0: sources[0].scene.panel, p1: sources[1].scene.panel, p2: sources[2].scene.panel)
        for (source, mesh) in zip(sources, meshes) {
            let scene = source.scene
            let panel = scene.panel
            let index = Int(panel.k)
            triangles += mesh.faceCount

            let (cx0, cx1) = panelXBounds(panel: index, reveal: panel.reveal, pad: 1)
            let (kx0, kx1) = panelXBounds(panel: index, reveal: panel.reveal, pad: strokePadPlate)
            let vx0 = max(0, kx0 * 2)
            let vx1 = min(raster.visibility.width - 1, kx1 * 2)
            let visX0 = max(0, vx0 - 6)
            let visX1 = min(raster.visibility.width, max(vx1 + 6, cx1 * 2))
            let visScissor = MTLScissorRect(x: visX0, y: 0, width: max(0, visX1 - visX0),
                                            height: raster.visibility.height)
            let sparkScissor = MTLScissorRect(x: cx0, y: 0, width: max(0, cx1 - cx0), height: h)
            let invNear: Float = 1.0 / scene.camera.columns.3.z

            try raster.encode(in: cmd, mesh: mesh, worldToClip: scene.camera,
                              worldToShadow: scene.shadow, nonCasters: scene.nonCasters,
                              scissor: visScissor)
            try drawSparks(cmd, scene: scene, scissor: sparkScissor)
            try compute(contours, [raster.visibility, raster.depth], panel, over: raster.visibility, mesh: mesh,
                        columns: vx0..<vx1, invNear: invNear)
            try compute(shadePanel, [raster.visibility, raster.shadow, plate, sparks], panel, over: plate,
                        mesh: mesh, columns: cx0..<cx1)
        }
        try compute(effectsAll, [plate, light], panels, over: plate, fullGroups: true)
        func blurPass(source: MTLTexture, temp: MTLTexture, radius: Float) throws {
            let r = max(1, Int32((Float(source.width) * radius).rounded()))
            for _ in 0..<3 {
                try compute(blur, [source, temp], SIMD2<Int32>(r, 0), over: temp)
                try compute(blur, [temp, source], SIMD2<Int32>(0, r), over: source)
            }
        }
        try blurPass(source: light, temp: scratch, radius: 0.009)
        try compute(
            diffuseAndHighlights, [plate, light, scratch],
            DiffuseHighlightsParams(strength: 0.19 + 0.052 * panels.p2.force, threshold: 288),
            over: plate, fullGroups: true)
        try blurPass(source: scratch, temp: light, radius: 0.027)
        try compute(diffuseAndPrint, [plate, scratch, target],
                    PrintParams(panel: panels.p2, glowStrength: 0.061), over: target)
        cmd.commit()
        pending.append(PendingFrame(meshes: meshes, commands: cmd, deliver: deliver))
    }
}
