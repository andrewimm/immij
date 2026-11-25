import ImmijCore
import Metal
import Testing
@testable import Immij

/// The GPU and CPU compositors must agree exactly, or exports won't match the screen.
@MainActor
@Suite struct RendererTests {
    func noise(_ size: PixelSize, colors: Int, seed: UInt64) -> IndexedBitmap {
        var s = seed
        return IndexedBitmap(size: size, pixels: (0..<(size.width * size.height)).map { _ in
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return UInt8((s >> 33) % UInt64(colors))
        })
    }

    func renderBGRA(_ stack: TextureStack, _ scene: RenderScene, scale: Int, overlay: RenderOverlay = .init()) -> [UInt8] {
        let w = scene.size.width * scale, h = scene.size.height * scale
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.pixelFormat, width: w, height: h, mipmapped: false)
        d.usage = .renderTarget
        d.storageMode = .shared
        let target = Renderer.device.makeTexture(descriptor: d)!
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        Renderer.render(scene, overlay: overlay,
                        viewport: RenderViewport(origin: .zero, scale: Float(scale), contentScale: 1, isDark: false),
                        layers: stack, pass: pass, present: nil)!.waitUntilCompleted()
        var out = [UInt8](repeating: 0, count: w * h * 4)
        out.withUnsafeMutableBytes {
            target.getBytes($0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        return out
    }

    @Test func gpuMatchesCPUAcrossEdits() {
        var sprite = Sprite(size: PixelSize(37, 21))
        sprite.isIndexZeroTransparent = false
        sprite.addLayer(); sprite.addLayer()
        let stack = TextureStack()
        for round in 0..<6 as Range<UInt64> {
            for (i, l) in sprite.layers.enumerated() {
                let key = CelKey(layer: l.id, frame: sprite.frames[0].id)
                sprite.setCel(noise(sprite.size, colors: 5 + i, seed: round * 10 + UInt64(i)), for: key)
            }
            if round == 3 { sprite.updateLayer(sprite.layers[2].id) { $0.isVisible = false } }
            if round == 4 { for _ in 0..<6 { sprite.addLayer() } }
            if round == 5 { sprite.palette[3] = RGB(1, 2, 3) }

            let layers = sprite.layers.filter(\.isVisible).map { sprite.cel(CelKey(layer: $0.id, frame: sprite.frames[0].id)) }
            let scene = RenderScene(size: sprite.size, layers: layers, palette: sprite.palette, isIndexZeroTransparent: false)
            for scale in [1, 3] {
                let expected = sprite.flattened(frame: 0).scaled(by: scale).pixels.flatMap { i -> [UInt8] in
                    let c = sprite.palette[Int(i)]
                    return [c.b, c.g, c.r, 255]
                }
                #expect(renderBGRA(stack, scene, scale: scale) == expected)
            }
        }
    }

    @Test func handlesNoVisibleLayers() {
        let scene = RenderScene(size: PixelSize(4, 4), layers: [], palette: .dmg, isIndexZeroTransparent: false)
        let c = Palette.dmg[0]
        #expect(Array(renderBGRA(TextureStack(), scene, scale: 1).prefix(4)) == [c.b, c.g, c.r, 255])
    }

    @Test func moreLayersThanMetalAllowsStillDraws() {
        let size = PixelSize(8, 8)
        let layers = (0..<2100).map { i -> IndexedBitmap in
            var b = IndexedBitmap(size: size)
            b[i % 8, (i / 8) % 8] = UInt8(1 + i % 20)
            return b
        }
        let scene = RenderScene(size: size, layers: layers, palette: .standard, isIndexZeroTransparent: false)
        let expected = Sprite.flatten(layers, size: size).pixels.flatMap { i -> [UInt8] in
            let c = Palette.standard[Int(i)]
            return [c.b, c.g, c.r, 255]
        }
        #expect(renderBGRA(TextureStack(), scene, scale: 1) == expected)
    }
}
