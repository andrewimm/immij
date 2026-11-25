import CoreGraphics
import ImmijCore
import Metal
import simd

/// Everything the GPU needs for one picture. Layers are bottom to top, visible ones only.
struct RenderScene {
    struct Onion {
        var bitmap: IndexedBitmap
        var tint: SIMD4<Float>
    }
    var size: PixelSize
    var layers: [IndexedBitmap]
    var onions: [Onion] = []
    var palette: Palette
    var isIndexZeroTransparent: Bool
}

struct RenderOverlay {
    var pixelGrid = false
    var tileSize: PixelSize?
    /// The part of the scene being edited; the rest is dimmed.
    var focus: PixelRect?
    var highlight: RenderHighlight?
    var selection: PixelRect?
    var cursor: PixelRect?
    /// Palette index shown under the cursor, or -1 for outline only.
    var cursorIndex = -1
    var phase: Float = 0
    var tracing: RenderTracing?
}

/// Every cell of a map using one tile.
struct RenderHighlight: Equatable {
    var map: TileMap
    var tile: Int
    var tileSize: PixelSize
}

struct RenderTracing {
    /// Nil while the picture is still loading.
    var texture: MTLTexture?
    var placement: Tracing
    var showsHandles = false
}

struct RenderViewport {
    /// Drawable position of the image's top-left corner.
    var origin: SIMD2<Float>
    /// Drawable pixels per image pixel.
    var scale: Float
    var contentScale: Float
    var isDark: Bool
}

/// A texture array plus a record of what each slice holds. Comparing copy-on-write bitmaps
/// is a pointer check when nothing changed. Views showing the same frame share one stack.
@MainActor
final class TextureStack {
    private var texture: MTLTexture?
    private var contents: [IndexedBitmap?] = []
    /// Last command buffer to read this texture. One queue, so waiting on it covers earlier ones.
    fileprivate var inFlight: MTLCommandBuffer?

    func purge() {
        texture = nil
        contents = []
        inFlight = nil
    }

    /// Metal's limit on array slices.
    private static let maxSlices = 2048

    /// Returns the texture and how many slices of it to composite.
    fileprivate func update(_ all: [IndexedBitmap], size: PixelSize) -> (MTLTexture, Int) {
        guard !all.isEmpty else {
            purge()
            return (Renderer.emptyTexture, 0)
        }
        let bitmaps = all.count <= Self.maxSlices ? all : [Sprite.flatten(all, size: size)]
        let fits = texture.map {
            $0.width == size.width && $0.height == size.height
                && $0.arrayLength >= bitmaps.count && $0.arrayLength <= 2 * bitmaps.count
        } ?? false
        if !fits {
            purge()
            guard let new = Renderer.makeArray(width: size.width, height: size.height, count: bitmaps.count) else {
                // Out of GPU memory: composite on the CPU instead, and failing that draw nothing.
                return bitmaps.count > 1 ? update([Sprite.flatten(bitmaps, size: size)], size: size) : (Renderer.emptyTexture, 0)
            }
            texture = new
            contents = Array(repeating: nil, count: bitmaps.count)
        }
        for (slice, bitmap) in bitmaps.enumerated() where contents[slice] != bitmap {
            // Shared with the GPU, so let it finish before rewriting a slice.
            inFlight?.waitUntilCompleted()
            inFlight = nil
            bitmap.pixels.withUnsafeBytes {
                texture!.replace(region: MTLRegionMake2D(0, 0, size.width, size.height), mipmapLevel: 0, slice: slice,
                                 withBytes: $0.baseAddress!, bytesPerRow: size.width, bytesPerImage: 0)
            }
            contents[slice] = bitmap
        }
        // Don't pin old pixels in slices no longer shown.
        for slice in bitmaps.count..<contents.count { contents[slice] = nil }
        return (texture!, bitmaps.count)
    }
}

/// Draws palette indices directly: layers stay as 8-bit index textures and the shader does
/// the palette lookup, so recolouring never touches pixel data.
@MainActor
enum Renderer {
    static let device = MTLCreateSystemDefaultDevice()!
    static let pixelFormat = MTLPixelFormat.bgra8Unorm
    private static let queue = device.makeCommandQueue()!
    private static let pipeline: MTLRenderPipelineState = {
        let library = device.makeDefaultLibrary()!
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "immij_vertex")
        d.fragmentFunction = library.makeFunction(name: "immij_fragment")
        d.colorAttachments[0].pixelFormat = pixelFormat
        return try! device.makeRenderPipelineState(descriptor: d)
    }()

    fileprivate static func makeArray(width: Int, height: Int, count: Int) -> MTLTexture? {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .r8Uint
        d.width = width
        d.height = height
        d.arrayLength = count
        d.usage = .shaderRead
        d.storageMode = .shared
        return device.makeTexture(descriptor: d)
    }
    private static func makeMarks(_ w: Int, _ h: Int, _ bytes: [UInt8]) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Uint, width: w, height: h, mipmapped: false)
        d.usage = .shaderRead
        let t = device.makeTexture(descriptor: d)
        t?.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w)
        return t
    }
    fileprivate static let blankMarks = makeMarks(1, 1, [0])!

    /// The last highlight drawn. One is enough: only the stage under the pointer has one.
    private static var marksCache: (key: RenderHighlight, texture: MTLTexture)?

    private static func highlightTexture(_ h: RenderHighlight) -> MTLTexture? {
        if let c = marksCache, c.key == h { return c.texture }
        guard let t = makeMarks(h.map.size.width, h.map.size.height, h.map.marks(of: h.tile)) else { return nil }
        marksCache = (h, t)
        return t
    }
    static func forgetHighlight() { marksCache = nil }

    fileprivate static let blankPicture: MTLTexture = {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
        d.usage = .shaderRead
        let t = device.makeTexture(descriptor: d)!
        t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 4), bytesPerRow: 4)
        return t
    }()

    /// Uploads a picture with mipmaps, so it stays smooth however far it's scaled down.
    static func makePicture(_ image: CGImage) -> MTLTexture? {
        let w = image.width, h = image.height
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: d),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let pixels = context.data else { return nil }
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w * 4)
        if texture.mipmapLevelCount > 1, let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            buffer.commit()
        }
        return texture
    }

    /// Bound when a stack has nothing in it; never sampled.
    fileprivate static let emptyTexture = makeArray(width: 1, height: 1, count: 1)!

    @discardableResult
    static func render(_ scene: RenderScene, overlay: RenderOverlay, viewport: RenderViewport,
                       layers layerStack: TextureStack, onions onionStack: TextureStack? = nil,
                       pass: MTLRenderPassDescriptor, present drawable: MTLDrawable?) -> MTLCommandBuffer? {
        let (layers, layerCount) = layerStack.update(scene.layers, size: scene.size)
        let (onions, onionCount) = onionStack?.update(scene.onions.map(\.bitmap), size: scene.size) ?? (emptyTexture, 0)

        var flags = 0
        if scene.isIndexZeroTransparent { flags |= ImmijFlagTransparent }
        if overlay.pixelGrid && viewport.scale >= 6 * viewport.contentScale { flags |= ImmijFlagPixelGrid }
        if let t = overlay.tileSize, Float(min(t.width, t.height)) * viewport.scale >= 8 { flags |= ImmijFlagTileGrid }
        if overlay.focus != nil { flags |= ImmijFlagFocus }
        let marks = overlay.highlight.flatMap(highlightTexture)
        if marks != nil { flags |= ImmijFlagHighlight }
        let tile = overlay.highlight?.tileSize ?? overlay.tileSize ?? PixelSize(8, 8)
        if overlay.selection != nil { flags |= ImmijFlagSelection }
        if overlay.cursor != nil { flags |= ImmijFlagCursor }

        if let t = overlay.tracing {
            if t.texture != nil, t.placement.isVisible { flags |= t.placement.isAbove ? ImmijFlagTracingAbove : ImmijFlagTracingBelow }
            if t.showsHandles { flags |= ImmijFlagTracingHandles }
        }
        let place = overlay.tracing?.placement

        func rect(_ r: PixelRect?) -> SIMD4<Int32> {
            r.map { SIMD4(Int32($0.x), Int32($0.y), Int32($0.width), Int32($0.height)) } ?? .zero
        }
        func gray(_ v: Float) -> SIMD4<Float> { SIMD4(v, v, v, 1) }
        let dark = viewport.isDark
        var uniforms = ImmijUniforms(
            origin: viewport.origin,
            imageSize: SIMD2(Int32(scene.size.width), Int32(scene.size.height)),
            cursor: rect(overlay.cursor),
            selection: rect(overlay.selection),
            focus: rect(overlay.focus),
            tileSize: SIMD2(Int32(tile.width), Int32(tile.height)),
            tracing: place.map { SIMD4(Float($0.x), Float($0.y), Float($0.width), Float($0.height)) } ?? SIMD4(0, 0, 1, 1),
            surround: gray(dark ? 0.11 : 0.90),
            checkerA: gray(dark ? 0.25 : 1.0),
            checkerB: gray(dark ? 0.20 : 0.93),
            scale: viewport.scale,
            phase: overlay.phase,
            contentScale: viewport.contentScale,
            tracingOpacity: Float(place?.opacity ?? 0),
            layerCount: Int32(layerCount),
            onionCount: Int32(onionCount),
            cursorIndex: Int32(overlay.cursorIndex),
            flags: Int32(flags))

        // Out-of-range indices can't occur in a valid document; magenta makes a bug obvious.
        var palette = [SIMD4<UInt8>](repeating: SIMD4(255, 0, 255, 255), count: 256)
        for (i, c) in scene.palette.colors.enumerated() { palette[i] = SIMD4(c.r, c.g, c.b, 255) }
        var tints = scene.onions.map(\.tint)
        if tints.isEmpty { tints = [.zero] }

        guard let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ImmijUniforms>.stride, index: 0)
        encoder.setFragmentBytes(palette, length: 256 * 4, index: 1)
        encoder.setFragmentBytes(tints, length: tints.count * MemoryLayout<SIMD4<Float>>.stride, index: 2)
        encoder.setFragmentTexture(layers, index: 0)
        encoder.setFragmentTexture(onions, index: 1)
        encoder.setFragmentTexture(overlay.tracing?.texture ?? blankPicture, index: 2)
        encoder.setFragmentTexture(marks ?? blankMarks, index: 3)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        if let drawable { buffer.present(drawable) }
        buffer.commit()
        layerStack.inFlight = buffer
        onionStack?.inFlight = buffer
        return buffer
    }
}
