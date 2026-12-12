import Metal
import simd

/// Indexed triangles for generated frames. Each vertex holds four packed float3
/// values (position, color, local coordinates, normal). Faces are uint4 values
/// (three zero-based vertex indices and a material ID). Buffers must stay
/// unchanged until the last command buffer using them has completed.
public struct TriangleMesh {
    public let vertices: MTLBuffer
    public let faces: MTLBuffer
    public let faceCount: Int

    public init(vertices: MTLBuffer, faces: MTLBuffer, faceCount: Int) throws {
        guard vertices.length >= 48, faceCount > 0, faceCount <= faces.length / 16,
              faceCount <= 1 << 24 else {
            throw MVEError.pipelineStateFailed("Invalid triangle buffer sizes")
        }
        self.vertices = vertices
        self.faces = faces
        self.faceCount = faceCount
    }
}

/// Both projections use reversed depth (near = 1). Encode shading before
/// reusing the attachments for another camera on the same queue.
public final class TriangleRasterizer {
    public enum VisibilityFormat {
        /// RGBA32Float: (1/clip.w, bary.u, bary.v, faceId).
        case full
        /// RG32Uint stores the one-based face in the low 25 bits and the material
        /// (clamped to 127) above it. The second word holds two UNorm16 weights.
        /// Zero identifies the background. Read camera depth from `depth`.
        case compact
    }

    /// Visibility attachment: RGBA32Float for `.full`, RG32Uint for `.compact`.
    public let visibility: MTLTexture
    public let shadow: MTLTexture
    /// Stored only in compact mode.
    public let depth: MTLTexture
    public let visibilityFormat: VisibilityFormat
    private let cameraPipeline, shadowPipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState

    public init(ctx: MetalContext, width: Int, height: Int, shadowSize: Int,
                visibilityFormat: VisibilityFormat = .full) throws {
        self.visibilityFormat = visibilityFormat
        func attachment(_ format: MTLPixelFormat, _ w: Int, _ h: Int) throws -> MTLTexture {
            guard (1...16384).contains(w), (1...16384).contains(h) else {
                throw MVEError.pipelineStateFailed("Invalid attachment dimensions")
            }
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: w, height: h, mipmapped: false)
            desc.storageMode = .private
            desc.usage = [.renderTarget, .shaderRead]
            guard let texture = ctx.device.makeTexture(descriptor: desc) else {
                throw MVEError.pipelineStateFailed("Triangle attachment allocation failed")
            }
            return texture
        }
        let visPixelFormat: MTLPixelFormat = visibilityFormat == .compact ? .rg32Uint : .rgba32Float
        visibility = try attachment(visPixelFormat, width, height)
        depth = try attachment(.depth32Float, width, height)
        shadow = try attachment(.depth32Float, shadowSize, shadowSize)
        let options = MTLCompileOptions()
        if #available(macOS 15, *) { options.mathMode = .fast }
        else { options.fastMathEnabled = true }
        let library = try ctx.device.makeLibrary(source: Self.source, options: options)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "projectShadow")
        descriptor.depthAttachmentPixelFormat = .depth32Float
        shadowPipeline = try ctx.device.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = library.makeFunction(name: "projectTriangle")
        descriptor.colorAttachments[0].pixelFormat = visPixelFormat
        descriptor.fragmentFunction = library.makeFunction(
            name: visibilityFormat == .compact ? "recordVisibilityCompact" : "recordVisibility")
        cameraPipeline = try ctx.device.makeRenderPipelineState(descriptor: descriptor)
        let state = MTLDepthStencilDescriptor()
        state.depthCompareFunction = .greater
        state.isDepthWriteEnabled = true
        guard let depthState = ctx.device.makeDepthStencilState(descriptor: state) else {
            throw MVEError.pipelineStateFailed("Depth state allocation failed")
        }
        self.depthState = depthState
    }

    /// Bit i in nonCasters excludes material i from the shadow map.
    /// The optional scissor clips camera visibility only. Shadows use the entire mesh.
    public func encode(in commands: MTLCommandBuffer, mesh: TriangleMesh,
                       worldToClip: simd_float4x4, worldToShadow: simd_float4x4,
                       nonCasters: UInt32 = 0, scissor: MTLScissorRect? = nil) throws {
        if let scissor, scissor.x < 0 || scissor.y < 0 || scissor.width < 0 || scissor.height < 0 {
            throw MVEError.pipelineStateFailed("Negative visibility scissor")
        }
        for isShadow in [true, false] {
            let pass = MTLRenderPassDescriptor()
            pass.depthAttachment.texture = isShadow ? shadow : depth
            pass.depthAttachment.clearDepth = 0
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.storeAction = (isShadow || visibilityFormat == .compact) ? .store : .dontCare
            if !isShadow {
                pass.colorAttachments[0].texture = visibility
                pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
            }
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
                throw MVEError.pipelineStateFailed("Triangle render encoder")
            }
            encoder.label = isShadow ? "Shadow" : "Visibility"
            var shouldDraw = true
            if !isShadow, let scissor {
                let x = min(scissor.x, visibility.width)
                let y = min(scissor.y, visibility.height)
                let w = min(scissor.width, visibility.width - x)
                let h = min(scissor.height, visibility.height - y)
                if w > 0, h > 0 {
                    encoder.setScissorRect(MTLScissorRect(x: x, y: y, width: w, height: h))
                } else {
                    shouldDraw = false
                }
            }
            if shouldDraw {
                encoder.setRenderPipelineState(isShadow ? shadowPipeline : cameraPipeline)
                encoder.setDepthStencilState(depthState)
                encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
                encoder.setVertexBuffer(mesh.faces, offset: 0, index: 1)
                var projection = isShadow ? worldToShadow : worldToClip
                var mask: UInt32 = isShadow ? nonCasters : 0
                var count = UInt32(mesh.vertices.length / 48)
                encoder.setVertexBytes(&projection, length: 64, index: 2)
                encoder.setVertexBytes(&mask, length: 4, index: 3)
                encoder.setVertexBytes(&count, length: 4, index: 4)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.faceCount * 3)
            }
            encoder.endEncoding()
        }
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { packed_float3 position, color, local, normal; };
    struct ShadowProjected {
        float4 position [[position]];
    };
    struct Projected {
        float4 position [[position]];
        float2 weights;
        uint face [[flat]];
    };
    vertex ShadowProjected projectShadow(uint i [[vertex_id]],
        device const Vertex *vertices [[buffer(0)]], device const uint4 *faces [[buffer(1)]],
        constant float4x4 &projection [[buffer(2)]], constant uint &mask [[buffer(3)]],
        constant uint &count [[buffer(4)]]) {
        uint4 face = faces[i / 3];
        if (any(face.xyz >= count) || (face.w < 32 && (mask & (1u << face.w))))
            return {float4(0, 0, -1, 1)};
        float3 p = vertices[face[i % 3]].position;
        return {projection * float4(p, 1)};
    }
    vertex Projected projectTriangle(uint i [[vertex_id]],
        device const Vertex *vertices [[buffer(0)]], device const uint4 *faces [[buffer(1)]],
        constant float4x4 &projection [[buffer(2)]], constant uint &mask [[buffer(3)]],
        constant uint &count [[buffer(4)]]) {
        uint4 face = faces[i / 3];
        uint corner = i % 3;
        if (any(face.xyz >= count) || (face.w < 32 && (mask & (1u << face.w))))
            return {float4(0, 0, -1, 1), float2(0), 0};
        float3 p = vertices[face[corner]].position;
        uint packed = (min(face.w, 127u) << 25) | (i / 3 + 1);
        return {projection * float4(p, 1), float2(corner == 1, corner == 2), packed};
    }
    fragment float4 recordVisibility(Projected in [[stage_in]]) {
        return float4(in.position.w, in.weights, float(in.face & 0x01ffffffu));
    }
    fragment uint2 recordVisibilityCompact(Projected in [[stage_in]]) {
        uint2 w = uint2(saturate(in.weights) * 65535.f + 0.5f);
        return uint2(in.face, w.x | (w.y << 16));
    }
    """
}
