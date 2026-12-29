// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Printer artwork is presentation data, never a printable object.
import Foundation

struct BedArtPaths: Equatable, Sendable {
    let model: String
    let texture: String

    init(_ options: [String: String] = [:]) {
        model = options["bed_custom_model"] ?? ""
        texture = options["bed_custom_texture"] ?? ""
    }

    /// The sandbox UUID may change across installations. Resolve only the app-owned
    /// suffix, never a desktop path or a file outside the two artwork folders.
    static func local(_ path: String, support: URL) throws -> URL {
        let marker = "/Library/Application Support/"
        guard path.hasPrefix("/"), !path.utf8.contains(0),
              let range = path.range(of: marker, options: .backwards) else { throw CocoaError(.fileReadNoPermission) }
        let parts = path[range.upperBound...].split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              (parts.count == 3 && parts[0] == "orcapad-data" && parts[1] == "bed") ||
              ((parts.count == 2 || parts.count == 3) && parts[0] == "BedArt") else {
            throw CocoaError(.fileReadNoPermission)
        }
        let base = support.resolvingSymlinksInPath()
        let url = parts.reduce(base) { $0.appendingPathComponent($1, isDirectory: false) }
        guard url.resolvingSymlinksInPath().path == url.path else { throw CocoaError(.fileReadNoPermission) }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, let size = info.fileSize, (1...16 * 1024 * 1024).contains(size) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return url
    }
}

#if os(iOS)
import ImageIO
import MetalKit
import OrcaBridge
import simd

private struct BedImage: Sendable {
    let rgba: Data
    let width: Int
    let height: Int

    static func read(_ url: URL) throws -> Self {
        if url.pathExtension.lowercased() == "svg" {
            let svg = try DesktopBedFiles.texture(at: url.path)
            return Self(rgba: svg.rgba, width: svg.width, height: svg.height)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1536,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard url.pathExtension.lowercased() == "png",
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              (1...1536).contains(image.width), (1...1536).contains(image.height) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let w = image.width, h = image.height
        var pixels = Data(count: w * h * 4)
        try pixels.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            guard let context = CGContext(data: bytes.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                              CGBitmapInfo.byteOrder32Big.rawValue) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return Self(rgba: pixels, width: w, height: h)
    }
}

private struct BedPayload: Sendable {
    var triangles: Data?
    var image: BedImage?

    static func read(_ paths: BedArtPaths) -> Self {
        var result = Self()
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return result }
        if !paths.model.isEmpty, let file = try? BedArtPaths.local(paths.model, support: support),
           file.pathExtension.lowercased() == "stl" {
            result.triangles = try? DesktopBedFiles.triangles(at: file.path)
        }
        if !paths.texture.isEmpty, let file = try? BedArtPaths.local(paths.texture, support: support) {
            result.image = try? BedImage.read(file)
        }
        return result
    }
}

@MainActor
final class BedArtwork {
    private weak var view: MTKView?
    private let device: MTLDevice
    private let report: (String) -> Void
    private var paths = BedArtPaths()
    private var pending: Task<Void, Never>?
    private var modelPipeline: MTLRenderPipelineState?
    private var texturePipeline: MTLRenderPipelineState?
    private var model: MTLBuffer?
    private var texture: MTLTexture?

    init(view: MTKView, device: MTLDevice, report: @escaping (String) -> Void) {
        self.view = view
        self.device = device
        self.report = report
    }

    var hasModel: Bool { model != nil }

    func load(_ next: BedArtPaths) {
        guard paths != next else { return }
        paths = next
        pending?.cancel()
        model = nil
        texture = nil
        guard next != BedArtPaths() else { return }
        pending = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let payload = await Task.detached(priority: .utility) { BedPayload.read(next) }.value
            guard let self, !Task.isCancelled, paths == next, let view else { return }
            do {
                if texturePipeline == nil {
                    let library = try await device.makeLibrary(source: Self.source, options: nil)
                    guard !Task.isCancelled, paths == next else { return }
                    modelPipeline = try pipeline(view, library, "bedMesh", "bedSolid", blend: false)
                    texturePipeline = try pipeline(view, library, "bedQuad", "bedImage", blend: true)
                }
                if let data = payload.triangles {
                    model = data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> MTLBuffer? in
                        guard let base = b.baseAddress else { return nil }
                        return device.makeBuffer(bytes: base, length: b.count, options: .storageModeShared)
                    }
                }
                if let image = payload.image {
                    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                        width: image.width, height: image.height, mipmapped: false)
                    desc.usage = .shaderRead
                    desc.storageMode = .shared
                    if let target = device.makeTexture(descriptor: desc) {
                        image.rgba.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                            guard let base = b.baseAddress else { return }
                            target.replace(region: MTLRegionMake2D(0, 0, image.width, image.height),
                                           mipmapLevel: 0, withBytes: base, bytesPerRow: image.width * 4)
                        }
                        texture = target
                    }
                }
                if !next.model.isEmpty && model == nil { report("Could not display the custom bed model.") }
                if !next.texture.isEmpty && texture == nil { report("Could not display the custom bed texture.") }
            } catch {
                guard !Task.isCancelled, paths == next else { return }
                report("Bed artwork unavailable: \(error.localizedDescription)")
            }
        }
    }

    private func pipeline(_ view: MTKView, _ library: MTLLibrary, _ vertex: String, _ fragment: String,
                          blend: Bool) throws -> MTLRenderPipelineState {
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: vertex)
        desc.fragmentFunction = library.makeFunction(name: fragment)
        desc.rasterSampleCount = view.sampleCount
        desc.depthAttachmentPixelFormat = view.depthStencilPixelFormat
        desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
        if blend {
            desc.colorAttachments[0].isBlendingEnabled = true
            desc.colorAttachments[0].sourceRGBBlendFactor = .one
            desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        return try device.makeRenderPipelineState(descriptor: desc)
    }

    func draw(_ encoder: MTLRenderCommandEncoder, matrix: simd_float4x4, size: SIMD2<Float>) {
        guard model != nil || texture != nil else { return }
        var mvp = matrix
        encoder.setVertexBytes(&mvp, length: MemoryLayout<simd_float4x4>.stride, index: 1)
        if let model, let modelPipeline {
            encoder.setRenderPipelineState(modelPipeline)
            encoder.setVertexBuffer(model, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: model.length / 12)
        }
        if let texture, let texturePipeline {
            var parameters = SIMD4<Float>(size.x, size.y, paths.texture.lowercased().hasSuffix(".svg") ? 1 : 0, 0)
            encoder.setRenderPipelineState(texturePipeline)
            encoder.setVertexBytes(&parameters, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.setFragmentTexture(nil, index: 0)
        }
    }

    // Isolate optional shaders so the standard renderer still works on a pipeline failure.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct BedVertex { float4 position [[position]]; float3 value; };
    vertex BedVertex bedMesh(uint i [[vertex_id]], const device packed_float3 *v [[buffer(0)]],
                             constant float4x4 &m [[buffer(1)]]) {
        float3 p = float3(v[i]);
        return {m * float4(p, 1.0), p};
    }
    fragment float4 bedSolid(BedVertex in [[stage_in]]) {
        float3 n = cross(dfdx(in.value), dfdy(in.value));
        float light = abs(dot(n, normalize(float3(0.3,1.0,0.2)))) * rsqrt(max(dot(n,n),1e-12f));
        return float4(float3(0.23,0.26,0.30) * (0.48 + 0.52 * light), 1.0);
    }
    vertex BedVertex bedQuad(uint i [[vertex_id]], constant float4 &s [[buffer(0)]],
                             constant float4x4 &m [[buffer(1)]]) {
        float2 uv = float2(float(i & 1u), float(i >> 1u));
        float2 xz = (uv - 0.5) * s.xy;
        return {m * float4(xz.x, -0.1, xz.y, 1.0), float3(uv, s.z)};
    }
    fragment float4 bedImage(BedVertex in [[stage_in]], texture2d<float> art [[texture(0)]]) {
        constexpr sampler linearSampler(address::clamp_to_edge, filter::linear);
        float4 color = art.sample(linearSampler, in.value.xy);
        if (in.value.z > 0.5) color.rgb *= color.a;
        return color;
    }
    """
}
#endif
