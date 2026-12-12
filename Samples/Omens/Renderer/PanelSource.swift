import Metal
import MetalVideoEngine
import OmensScene

/// Each panel owns one C++ stage. Only the uploaded mesh outlives the
/// preparation and encoding of this frame. Metal copies spark data at setBytes.
final class PanelSource {
    private let stage: OpaquePointer
    private let index: Int32
    private(set) var scene = Scene()
    private var vertices, faces: MTLBuffer?

    init(index: Int) throws {
        guard let stage = createStage() else {
            throw MVEError.pipelineStateFailed("Scene storage allocation")
        }
        self.stage = stage
        self.index = Int32(index)
    }

    deinit { destroyStage(stage) }

    func prepare(device: MTLDevice, width: Int, height: Int, shadowSize: Int,
                 frame: Int, reusing mesh: TriangleMesh?) {
        scene = makeScene(stage, Int32(width), Int32(height), Int32(shadowSize), Int32(frame), index)
        func upload(_ data: UnsafeRawPointer, bytes: Int, reuse: MTLBuffer?) -> MTLBuffer? {
            if let reuse, reuse.length == bytes {
                reuse.contents().copyMemory(from: data, byteCount: bytes)
                return reuse
            }
            return device.makeBuffer(bytes: data, length: bytes, options: .storageModeShared)
        }
        vertices = upload(scene.vertices, bytes: Int(scene.vertexCount) * 48, reuse: mesh?.vertices)
        faces = upload(scene.faces, bytes: Int(scene.faceCount) * 16, reuse: mesh?.faces)
    }

    func mesh() throws -> TriangleMesh {
        guard let vertices, let faces else { throw MVEError.pipelineStateFailed("Mesh upload") }
        return try TriangleMesh(vertices: vertices, faces: faces, faceCount: Int(scene.faceCount))
    }
}
