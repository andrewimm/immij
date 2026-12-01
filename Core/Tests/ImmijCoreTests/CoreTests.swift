import Foundation
import ImageIO
import Testing
@testable import ImmijCore

/// Deterministic noise so failures reproduce.
func noise(_ w: Int, _ h: Int, colors: Int, seed: UInt64 = 1) -> IndexedBitmap {
    var s = seed
    return IndexedBitmap(size: PixelSize(w, h), pixels: (0..<(w * h)).map { _ in
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return UInt8((s >> 33) % UInt64(colors))
    })
}

func palette(_ n: Int) -> Palette {
    var colors: [RGB] = []
    for i in 0..<n {
        let blue = (i * 7) % 256
        colors.append(RGB(UInt8(i), UInt8(255 - i), UInt8(blue)))
    }
    return Palette(name: "t", colors: colors)
}

/// Decodes with Apple's decoder, so our encoders are checked independently of our own code.
func systemDecode(_ data: Data, frame: Int = 0) throws -> (count: Int, rgba: [UInt8]) {
    let src = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let img = try #require(CGImageSourceCreateImageAtIndex(src, frame, nil))
    var rgba = [UInt8](repeating: 0, count: img.width * img.height * 4)
    rgba.withUnsafeMutableBytes {
        let ctx = CGContext(data: $0.baseAddress, width: img.width, height: img.height, bitsPerComponent: 8,
                            bytesPerRow: img.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    }
    return (CGImageSourceGetCount(src), rgba)
}

func expectedRGBA(_ b: IndexedBitmap, _ p: Palette) -> [UInt8] {
    b.pixels.flatMap { i -> [UInt8] in
        if i == 0 { return [0, 0, 0, 0] }
        let c = p[Int(i)]
        return [c.r, c.g, c.b, 255]
    }
}

@Suite struct Codecs {
    @Test(arguments: [2, 3, 4, 5, 16, 17, 255, 256], [1, 7, 32, 33])
    func pngRoundTripsAtEveryBitDepth(colors: Int, width: Int) throws {
        let b = noise(width, 13, colors: colors), p = palette(colors)
        let data = PNG.encode(b, palette: p, transparent: true)
        let d = try PNG.decodeIndexed(data)
        #expect(d.bitmap == b)
        #expect(d.colors == p.colors)
        #expect(try systemDecode(data).rgba == expectedRGBA(b, p))
    }

    @Test func pngHandlesIncompressibleLargeImages() throws {
        let b = noise(513, 511, colors: 256)
        #expect(try PNG.decodeIndexed(PNG.encode(b, palette: palette(256), transparent: true)).bitmap == b)
    }

    @Test func damagedPNGsThrowRatherThanCrash() {
        let good = [UInt8](PNG.encode(noise(9, 9, colors: 5), palette: palette(5), transparent: true))
        for n in 0..<good.count {
            #expect(throws: (any Error).self) {
                let d = try PNG.decodeIndexed(Data(good.prefix(n)))
                _ = d // A missing IEND is tolerable; anything shorter must fail.
                if n >= good.count - 12 { throw PNG.Failure.corrupt("ok") }
            }
            var flipped = good
            flipped[n] ^= 0xFF
            _ = try? PNG.decodeIndexed(Data(flipped))
        }
    }

    // Small palettes widen codes fast; large noisy frames overflow the 4096-entry table.
    @Test(arguments: [2, 3, 4, 16, 200, 256], [(1, 1), (5, 3), (64, 64), (300, 200)])
    func gifMatchesSystemDecoder(colors: Int, dims: (Int, Int)) throws {
        let p = palette(colors)
        let frames = (1...3).map { (bitmap: noise(dims.0, dims.1, colors: colors, seed: UInt64($0)), durationMS: 100) }
        let data = GIF.encode(frames, palette: p, transparent: true)
        for i in 0..<3 {
            let d = try systemDecode(data, frame: i)
            #expect(d.count == 3)
            #expect(d.rgba == expectedRGBA(frames[i].bitmap, p))
        }
    }

    @Test(arguments: 1...400)
    func gifSurvivesEveryCodeWidthBoundary(length: Int) throws {
        let b = noise(length, 1, colors: 2, seed: 9)
        let d = try systemDecode(GIF.encode([(b, 100)], palette: palette(2), transparent: true))
        #expect(d.rgba == expectedRGBA(b, palette(2)))
    }

    @Test func apngMatchesSystemDecoder() throws {
        let p = palette(40)
        let frames = (1...4).map { (bitmap: noise(20, 11, colors: 40, seed: UInt64($0)), durationMS: $0 * 50) }
        let data = PNG.encodeAnimated(frames, palette: p, transparent: true)
        for i in 0..<4 {
            let d = try systemDecode(data, frame: i)
            #expect(d.count == 4)
            #expect(d.rgba == expectedRGBA(frames[i].bitmap, p))
        }
    }

    @Test func trueColorExportsKeepEveryPixel() throws {
        let b = noise(31, 17, colors: 64), p = palette(64)
        for format in [TrueColorFormat.png, .tiff] {
            let data = try #require(format.encode(b.cgImage(palette: p, transparent: true)))
            #expect(try systemDecode(data).rgba == expectedRGBA(b, p))
        }
    }

    @Test func importKeepsIndicesOrBuildsLosslessPalette() throws {
        let b = noise(16, 16, colors: 9), p = palette(9)
        let exact = try ImageImport.sprite(from: PNG.encode(b, palette: p, transparent: true), name: "x")
        #expect(exact.flattened(frame: 0) == b)
        #expect(exact.palette.colors == p.colors)

        let rgba = try #require(TrueColorFormat.png.encode(b.cgImage(palette: p, transparent: true)))
        let viaRGBA = try ImageImport.sprite(from: rgba, name: "x")
        #expect(expectedRGBA(viaRGBA.flattened(frame: 0), viaRGBA.palette) == expectedRGBA(b, p))
    }
}

@Suite struct Documents {
    func sample() -> Sprite {
        var s = Sprite(size: PixelSize(24, 16))
        s.addLayer(); s.addLayer()
        s.addFrame(after: 0, duplicating: false)
        s.setDuration(250, frame: 1)
        s.updateLayer(s.layers[1].id) { $0.isVisible = false; $0.isLocked = true; $0.name = "Ünïcode / name" }
        for (i, l) in s.layers.enumerated() {
            s.setCel(noise(24, 16, colors: s.palette.count, seed: UInt64(i + 1)), for: CelKey(layer: l.id, frame: s.frames[0].id))
        }
        return s
    }

    @Test func packageRoundTrips() throws {
        let s = sample()
        #expect(try SpriteFile.read(wrapper: SpriteFile.wrapper(for: s)) == s)
    }

    @Test func badPackagesAreRejected() throws {
        var files = try SpriteFile.files(for: sample())
        let cel = files.keys.first { $0.hasPrefix("cels/") }!
        files[cel] = PNG.encode(noise(3, 3, colors: 2), palette: palette(2), transparent: true)
        #expect(throws: SpriteFile.Failure.self) { try SpriteFile.read { files[$0] } }
        files[cel] = nil
        #expect(throws: SpriteFile.Failure.self) { try SpriteFile.read { files[$0] } }
        files["manifest.json"] = Data(#"{"version": 99, "shape": "unknown"}"#.utf8)
        #expect(throws: SpriteFile.Failure.self) { try SpriteFile.read { files[$0] } }
    }

    @Test func expandingAndDuplicateCelsAreRejected() throws {
        let layer = UUID(), frames = (0..<200).map { _ in UUID() }
        func manifest(_ size: Int, _ cels: [UUID]) throws -> Data {
            try JSONSerialization.data(withJSONObject: [
                "version": 1, "width": size, "height": size, "indexZeroTransparent": true,
                "layers": [["id": layer.uuidString, "name": "x", "isVisible": true, "isLocked": false]],
                "frames": frames.map { ["id": $0.uuidString, "durationMS": 100] },
                "cels": cels.map { ["layer": layer.uuidString, "frame": $0.uuidString, "file": "a.png"] },
            ] as [String: Any])
        }
        func read(_ m: Data, _ png: Data) throws -> Sprite {
            let palette = try JSONEncoder().encode(Palette.standard)
            return try SpriteFile.read { $0 == "manifest.json" ? m : $0 == "palette.json" ? palette : png }
        }
        let tiny = PNG.encode(IndexedBitmap(size: PixelSize(8, 8), pixels: Array(repeating: 1, count: 64)), palette: .standard, transparent: true)
        #expect(try read(manifest(8, frames), tiny).cels.count == 200)
        #expect(throws: SpriteFile.Failure.self) { try read(manifest(8, [frames[0], frames[0]]), tiny) }
        // Must be refused up front for its total size, not after decoding something.
        #expect { try read(manifest(4096, frames), tiny) } throws: { error in
            if case SpriteFile.Failure.tooLarge = error { true } else { false }
        }
        #expect(throws: SpriteFile.Failure.self) { try read(manifest(4096, [frames[0]]), tiny) }
    }

    @Test func refusalsCarryAReasonForTheOpenAlert() {
        let failures: [any LocalizedError] = [SpriteFile.Failure.tooLarge, SpriteFile.Failure.newer(9), SpriteFile.Failure.missing("x"),
                                              SpriteFile.Failure.invalid("x"), PNG.Failure.corrupt("x")]
        for f in failures { #expect(f.failureReason?.isEmpty == false) }
    }

    @Test func layersFlattenTopDownAndSkipHidden() {
        var s = Sprite(size: PixelSize(2, 1))
        let top = s.addLayer()
        let f = s.frames[0].id
        s.setCel(IndexedBitmap(size: s.size, pixels: [1, 1]), for: CelKey(layer: s.layers[0].id, frame: f))
        s.setCel(IndexedBitmap(size: s.size, pixels: [0, 2]), for: CelKey(layer: top, frame: f))
        #expect(s.flattened(frame: 0).pixels == [1, 2])
        s.updateLayer(top) { $0.isVisible = false }
        #expect(s.flattened(frame: 0).pixels == [1, 1])
        s.updateLayer(top) { $0.isVisible = true }
        s.mergeDown(top)
        #expect(s.layers.count == 1)
        #expect(s.flattened(frame: 0).pixels == [1, 2])
    }

    @Test func movingAColorNeverChangesHowArtLooks() {
        let before = sample()
        for (from, to) in [(1, 5), (5, 1), (3, 4), (23, 1)] {
            var s = before
            s.moveColor(from: from, to: to)
            let a = before.flattened(frame: 0), b = s.flattened(frame: 0)
            #expect(a.pixels.map { before.palette[Int($0)] } == b.pixels.map { s.palette[Int($0)] })
            s.moveColor(from: to, to: from)
            #expect(s == before)
        }
    }

    @Test func shrinkingThePaletteLeavesNoDanglingIndices() {
        for mode in [Sprite.PaletteReplacement.keepIndices, .matchColors] {
            var s = sample()
            s.replacePalette(with: .dmg, mode: mode)
            #expect(s.cels.values.allSatisfy { $0.pixels.allSatisfy { $0 < 4 } })
        }
        var s = sample()
        while s.palette.count > 1 { s.removeColor(at: s.palette.count - 1) }
        #expect(s.cels.isEmpty)
    }

    @Test func resizeAnchorsContent() {
        var s = Sprite(size: PixelSize(2, 2))
        let k = CelKey(layer: s.layers[0].id, frame: s.frames[0].id)
        s.setCel(IndexedBitmap(size: s.size, pixels: [1, 2, 3, 4]), for: k)
        s.resizeCanvas(to: PixelSize(4, 4), anchorX: 0.5, anchorY: 1)
        #expect(s.cel(k)[1, 2] == 1 && s.cel(k)[2, 3] == 4)
        s.resizeCanvas(to: PixelSize(2, 2), anchorX: 0.5, anchorY: 1)
        #expect(s.cel(k).pixels == [1, 2, 3, 4])
    }

    @Test func sheetPlacesFramesWhereTheJSONSays() throws {
        var s = Sprite(size: PixelSize(5, 4))
        for _ in 0..<6 { s.addFrame(after: 0, duplicating: false) }
        for (i, f) in s.frames.enumerated() {
            s.setCel(noise(5, 4, colors: 8, seed: UInt64(i + 1)), for: CelKey(layer: s.layers[0].id, frame: f.id))
        }
        for layout in SpriteSheet.Layout.allCases {
            let o = SpriteSheet.Options(layout: layout, columns: 3, spacing: 2, margin: 1)
            let sheet = try #require(SpriteSheet(s, options: o))
            #expect(sheet.image.size == SpriteSheet.sheetSize(frame: s.size, count: 7, options: o))
            for (i, r) in sheet.frames.enumerated() {
                #expect(sheet.image.cropped(to: r) == s.flattened(frame: i))
            }
            _ = try sheet.json(sprite: s, name: "a", imageName: "a.png", scale: 2)
        }
    }
}

@Suite struct Drawing {
    @Test func floodFillRespectsWallsAndClip() {
        var b = IndexedBitmap(size: PixelSize(9, 9))
        b.stamp(Raster.rectangle(PixelRect(x: 2, y: 2, width: 5, height: 5), filled: false), index: 1)
        var inner = b
        inner.floodFill(from: PixelPoint(4, 4), index: 2)
        #expect(inner.pixels.filter { $0 == 2 }.count == 9)
        var outer = b
        outer.floodFill(from: PixelPoint(0, 0), index: 2)
        #expect(outer.pixels.filter { $0 == 2 }.count == 81 - 25)
        var clipped = b
        clipped.floodFill(from: PixelPoint(0, 0), index: 2, clip: PixelRect(x: 0, y: 0, width: 2, height: 3))
        #expect(clipped.pixels.filter { $0 == 2 }.count == 6)
    }

    @Test func floodFillMatchesBruteForce() {
        for seed in 1...30 as ClosedRange<UInt64> {
            let b = noise(20, 20, colors: 2, seed: seed)
            var fast = b
            fast.floodFill(from: PixelPoint(10, 10), index: 7)
            var slow = b, queue = [PixelPoint(10, 10)]
            let t = b[10, 10]
            while let p = queue.popLast() {
                guard b.bounds.contains(p), slow[p] == t else { continue }
                slow[p] = 7
                queue += [PixelPoint(p.x + 1, p.y), PixelPoint(p.x - 1, p.y), PixelPoint(p.x, p.y + 1), PixelPoint(p.x, p.y - 1)]
            }
            #expect(fast == slow)
        }
    }

    @Test func linesAreConnectedAndEllipsesSymmetric() {
        let l = Raster.line(PixelPoint(0, 0), PixelPoint(7, -3))
        #expect(l.first == PixelPoint(0, 0) && l.last == PixelPoint(7, -3) && l.count == 8)
        for (w, h) in [(1, 1), (2, 2), (7, 7), (8, 5), (16, 16)] {
            let pts = Set(Raster.ellipse(PixelRect(x: 0, y: 0, width: w, height: h), filled: false))
            #expect(!pts.isEmpty)
            #expect(pts.allSatisfy { pts.contains(PixelPoint(w - 1 - $0.x, $0.y)) && pts.contains(PixelPoint($0.x, h - 1 - $0.y)) })
        }
    }

    @Test func directShapesMatchTheReferenceRasteriser() {
        var rng: UInt64 = 3
        func rnd(_ n: Int) -> Int { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Int((rng >> 33) % UInt64(n)) }
        for _ in 0..<4000 {
            let r = PixelRect(x: rnd(60) - 25, y: rnd(60) - 25, width: 1 + rnd(70), height: 1 + rnd(70))
            let clip = rnd(2) == 0 ? nil : PixelRect(x: rnd(30) - 5, y: rnd(30) - 5, width: rnd(30), height: rnd(30))
            for filled in [true, false] {
                let blank = IndexedBitmap(size: PixelSize(24, 19))
                var a = blank, b = blank
                a.stamp(Raster.rectangle(r, filled: filled), index: 3, clip: clip)
                b.drawRectangle(r, filled: filled, index: 3, clip: clip)
                #expect(a == b)
                a = blank; b = blank
                a.stamp(Raster.ellipse(r, filled: filled), index: 3, clip: clip)
                b.drawEllipse(r, filled: filled, index: 3, clip: clip)
                #expect(a == b, "\(r) filled \(filled)")
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func shapesFarBiggerThanTheCanvasAreCheap() {
        var b = IndexedBitmap(size: PixelSize(64, 64))
        let r = PixelRect(x: -500_000, y: -500_000, width: 1_000_001, height: 1_000_001)
        for _ in 0..<1000 {
            b.drawRectangle(r, filled: true, index: 1)
            b.drawEllipse(r, filled: true, index: 2)
            b.drawEllipse(r, filled: false, index: 3)
        }
        #expect(b.pixels.allSatisfy { $0 == 2 })
    }

    @Test func pixelPerfectRemovesCorners() {
        let path = [PixelPoint(0, 0), PixelPoint(1, 0), PixelPoint(1, 1), PixelPoint(2, 1), PixelPoint(2, 2)]
        #expect(Raster.pixelPerfect(path) == [PixelPoint(0, 0), PixelPoint(1, 1), PixelPoint(2, 2)])
    }

    @Test func paletteTextFormatsRoundTrip() throws {
        let p = Palette.standard
        #expect(try PaletteText.parse(Data(PaletteText.gpl(p).utf8), fallbackName: "").colors == p.colors)
        #expect(try PaletteText.parse(Data(PaletteText.hexList(p).utf8), fallbackName: "").colors == p.colors)
        #expect(try PaletteText.parse(JSONEncoder().encode(p), fallbackName: "") == p)
        let jasc = Data("JASC-PAL\r\n0100\r\n2\r\n0 0 0\r\n255 128 1\r\n".utf8)
        #expect(try PaletteText.parse(jasc, fallbackName: "").colors == [RGB(0, 0, 0), RGB(255, 128, 1)])
        #expect(throws: PaletteText.Failure.self) { try PaletteText.parse(Data("hello".utf8), fallbackName: "") }
    }
}

@Suite struct Deltas {
    /// Every kind of edit, replayed at random, must undo and redo exactly.
    @Test func randomEditsRevertAndReapplyExactly() {
        var rng: UInt64 = 7
        func rnd(_ n: Int) -> Int { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Int((rng >> 33) % UInt64(n)) }
        var states = [Sprite(size: PixelSize(40, 30))]
        var deltas: [SpriteDelta] = []
        for _ in 0..<400 {
            var s = states.last!
            let layer = s.layers[rnd(s.layers.count)].id, frame = rnd(s.frames.count)
            let key = CelKey(layer: layer, frame: s.frames[frame].id)
            switch rnd(14) {
            case 0: s.addLayer(above: layer)
            case 1: s.duplicateLayer(layer)
            case 2: s.removeLayer(layer)
            case 3: s.mergeDown(layer)
            case 4: s.addFrame(after: frame, duplicating: rnd(2) == 0)
            case 5: s.removeFrame(at: frame)
            case 6: s.resizeCanvas(to: PixelSize(10 + rnd(50), 10 + rnd(50)), anchorX: 0.5, anchorY: 1)
            case 7: s.removeColor(at: 1 + rnd(max(1, s.palette.count - 1)))
            case 8: s.moveColor(from: 1 + rnd(20), to: 1 + rnd(20))
            case 9: s.replacePalette(with: Palette.builtIns[rnd(3)], mode: rnd(2) == 0 ? .keepIndices : .matchColors)
            case 10: s.setCel(IndexedBitmap(size: s.size), for: key)
            case 12:
                let l = s.addTileLayer(tileSize: PixelSize(8, 8))
                for _ in 0..<3 { s.addTile() }
                var m = s.map(CelKey(layer: l, frame: key.frame))
                for y in 0..<m.size.height { for x in 0..<m.size.width { m[x, y] = TileCell(tile: rnd(s.tileset!.count), flipX: rnd(2) == 0, flipY: rnd(2) == 0) } }
                s.setMap(m, for: CelKey(layer: l, frame: key.frame))
            case 13 where s.tileset != nil:
                let n = s.tileset!.count
                switch rnd(7) {
                case 6: if let c = try? s.tileConversion(of: layer, tileSize: PixelSize(8, 8), matchingFlips: rnd(2) == 0) { s.convert(c) }
                case 0: s.setTile(rnd(n), noise(8, 8, colors: max(1, s.palette.count), seed: UInt64(rnd(99))))
                case 1: s.removeTile(rnd(n))
                case 2: s.moveTile(from: rnd(n), to: rnd(n))
                case 3: s.rasterizeLayer(layer)
                case 4: s.makeUnique(PixelRect(x: 0, y: 0, width: 2, height: 2), in: key)
                default: s.addTile(copying: rnd(n))
                }
            case 11: s.tracing = rnd(3) == 0 ? nil : Tracing(image: s.tracing?.image ?? Tracings.image(9, 7), name: "t", x: Double(rnd(50)), y: 1, scale: 0.5)
            default:
                var b = s.cel(key)
                b.stamp(Raster.line(PixelPoint(rnd(60), rnd(60)), PixelPoint(rnd(60), rnd(60))), brush: 1 + rnd(4), index: UInt8(rnd(s.palette.count)))
                s.setCel(b, for: key)
            }
            if s.layers.count > 8 || s.frames.count > 8 { continue }
            deltas.append(SpriteDelta(from: states.last!, to: s))
            states.append(s)
        }
        var s = states.last!
        for i in deltas.indices.reversed() { s = deltas[i].reverted(from: s); #expect(s == states[i]) }
        for i in deltas.indices { s = deltas[i].applied(to: s); #expect(s == states[i + 1]) }
    }

    @Test func strokesOnHugeCanvasesCostKilobytes() {
        let a = Sprite(size: PixelSize(2048, 2048))
        var b = a
        let key = CelKey(layer: a.layers[0].id, frame: a.frames[0].id)
        var cel = b.cel(key)
        cel.stamp(Raster.line(PixelPoint(0, 0), PixelPoint(2047, 1900)), brush: 3, index: 4)
        b.setCel(cel, for: key)
        #expect(SpriteDelta(from: a, to: b).byteCount < 64 * 1024)
    }

    @Test func blankCheckSeesEveryPixel() {
        for size in [PixelSize(1, 1), PixelSize(2, 1), PixelSize(7, 9)] {
            #expect(IndexedBitmap(size: size).isBlank)
            for i in 0..<(size.width * size.height) {
                var b = IndexedBitmap(size: size)
                b[i % size.width, i / size.width] = 1
                #expect(!b.isBlank)
            }
        }
    }

    @Test func adlerMatchesDefinitionOnLongRuns() {
        let data = [UInt8](repeating: 255, count: 20_000)
        var a = 1, b = 0
        for v in data { a = (a + Int(v)) % 65521; b = (b + a) % 65521 }
        #expect(Zlib.adler32(data) == UInt32(b << 16 | a))
    }

    @Test func cachedSavesMatchFreshOnes() throws {
        let cache = CelCache()
        var s = Documents().sample()
        for step in 0..<4 {
            #expect(try SpriteFile.files(for: s, cache: cache) == SpriteFile.files(for: s))
            if step == 0 { s.palette[2] = RGB(9, 9, 9) }
            if step == 1 { s.setCel(noise(24, 16, colors: 3, seed: 99), for: CelKey(layer: s.layers[0].id, frame: s.frames[0].id)) }
            if step == 2 { s.removeLayer(s.layers[0].id) }
        }
    }

    @Test func thumbnailsMatchArtAtNativeSize() throws {
        let s = Documents().sample()
        let image = ThumbnailRenderer.image(s.visibleContent(frame: 0), size: s.size, palette: s.palette, transparent: true, maxDimension: 88)
        let full = s.flattened(frame: 0).cgImage(palette: s.palette, transparent: true)
        #expect(image.dataProvider?.data as Data? == full.dataProvider?.data as Data?)
        let big = Sprite(size: PixelSize(4096, 16))
        let t = ThumbnailRenderer.image(big.visibleContent(frame: 0), size: big.size, palette: big.palette, transparent: true, maxDimension: 88)
        #expect(t.width == 88 && t.height == 1)
    }
}

@Suite struct Finder {
    @Test func readerMatchesAFullLoad() throws {
        let s = Documents().sample()
        let reader = try SpriteReader(wrapper: SpriteFile.wrapper(for: s))
        for i in s.frames.indices { #expect(try reader.flattened(frame: i) == s.flattened(frame: i)) }
        #expect(reader.visibleCelCount(frames: 99) == 2, "the hidden layer and blank frame cost nothing")
    }

    @Test func celNamesCannotLeaveThePackage() throws {
        var files = try SpriteFile.files(for: Documents().sample())
        let name = try #require(files.keys.first { $0.hasPrefix("cels/") }).dropFirst(5)
        for bad in ["../../secret.png", "/etc/passwd", ".hidden.png", "a/b.png"] {
            var f = files
            let text = String(decoding: files["manifest.json"]!, as: UTF8.self)
            f["manifest.json"] = Data(text.replacingOccurrences(of: name, with: bad.replacingOccurrences(of: "/", with: "\\/")).utf8)
            #expect(throws: SpriteFile.Failure.self) { _ = try SpriteReader { f[$0] } }
        }
        files["cels/" + name] = nil
        _ = try SpriteReader { files[$0] }
    }

    @Test func pageEscapesNamesAndLoadsNothingRemote() throws {
        var s = Documents().sample()
        s.palette.name = "\"><script>alert(1)</script><img src=http://x/>"
        let page = try FinderPreview.page(SpriteReader(wrapper: SpriteFile.wrapper(for: s)), box: CGSize(width: 800, height: 600))
        #expect(!page.html.contains("<script") && !page.html.contains("<img src=http"))
        #expect(page.html.contains("24 × 16") && page.html.contains("3 layers") && page.html.contains("2 frames"))
        #expect(page.isAnimated)
        #expect(try systemDecode(page.image).count == 2)
    }

    @Test func oversizedAnimationsFallBackToOneFrame() throws {
        var s = Sprite(size: PixelSize(2048, 2048))
        for i in 0..<14 { s.addFrame(after: i, duplicating: false) }
        let page = try FinderPreview.page(SpriteReader(wrapper: SpriteFile.wrapper(for: s)), box: CGSize(width: 800, height: 600))
        #expect(!page.isAnimated && page.html.contains("showing frame 1"))
    }

    @Test func thumbnailsFitAndStayCrisp() {
        for (w, h) in [(1, 1), (32, 32), (20, 14), (1, 4096), (4096, 1), (160, 144), (300, 7)] {
            for box in [16.0, 32, 64, 128, 512] {
                for scale in [1.0, 2] {
                    let size = FinderPreview.thumbnailSize(for: PixelSize(w, h), in: CGSize(width: box, height: box), scale: scale)
                    #expect(size.width > 0 && size.height > 0 && size.width <= box + 0.5 && size.height <= box + 0.5)
                }
            }
        }
        #expect(FinderPreview.thumbnailSize(for: PixelSize(32, 32), in: CGSize(width: 512, height: 512), scale: 1).width == 512)
        #expect(FinderPreview.thumbnailSize(for: PixelSize(30, 30), in: CGSize(width: 256, height: 256), scale: 1).width == 240)
    }

    @Test func refusalsCanCrossXPC() throws {
        var errors: [any Error] = []
        for (path, text) in [("manifest.json", "{\"version\":1,"), ("palette.json", "{\"name\":\"x\",\"colors\":[\"#GG0000\"]}"), ("manifest.json", "{\"version\":9}")] {
            var files = try SpriteFile.files(for: Documents().sample())
            files[path] = Data(text.utf8)
            do { _ = try SpriteReader { files[$0] }; Issue.record("should be refused") } catch { errors.append(error) }
        }
        // XPC only carries property-list values here; a bad palette entry's error holds coding keys.
        func isPlain(_ e: any Error) -> Bool { (e as NSError).userInfo.values.allSatisfy { $0 is String } }
        #expect(errors.contains { !isPlain($0) }, "otherwise this test proves nothing")
        #expect(errors.allSatisfy { isPlain(FinderPreview.portableError($0)) })
    }
}

@Suite struct Tracings {
    static func image(_ w: Int, _ h: Int) -> TracingImage {
        let b = noise(w, h, colors: 8)
        return try! TracingImage(data: TrueColorFormat.png.encode(b.cgImage(palette: palette(8), transparent: true))!)
    }

    func sample() -> Sprite {
        var s = Documents().sample()
        s.tracing = Tracing(image: Self.image(100, 50), name: "idea / \u{1F331}", x: -3.25, y: 7.5, scale: 0.123, opacity: 0.4, isVisible: false, isAbove: true)
        return s
    }

    @Test func roundTripsWithOriginalBytes() throws {
        let s = sample()
        let back = try SpriteFile.read(wrapper: SpriteFile.wrapper(for: s))
        #expect(back == s)
        #expect(back.tracing?.image.data == s.tracing?.image.data)
    }

    @Test func onlyTracedDocumentsNeedTheNewVersion() throws {
        func version(_ s: Sprite) throws -> Int? {
            let m = try JSONSerialization.jsonObject(with: SpriteFile.files(for: s)["manifest.json"]!) as? [String: Any]
            return m?["version"] as? Int
        }
        var s = sample()
        #expect(try version(s) == 2)
        s.tracing = nil
        #expect(try version(s) == 1)
        #expect(try SpriteFile.files(for: s).keys.allSatisfy { !$0.hasPrefix("tracing") })
    }

    @Test func neverReachesArtOrFinder() throws {
        let traced = sample()
        var plain = traced
        plain.tracing = nil
        #expect(traced.flattened(frame: 0) == plain.flattened(frame: 0))
        // Finder's reader must not even load it.
        let files = try SpriteFile.files(for: traced)
        let reader = try SpriteReader { path in
            #expect(!path.hasPrefix("tracing"))
            return files[path]
        }
        #expect(try reader.flattened(frame: 0) == plain.flattened(frame: 0))
    }

    @Test func hostileTracingsAreRefusedOrTamed() throws {
        let files = try SpriteFile.files(for: sample())
        let key = try #require(files.keys.first { $0.hasPrefix("tracing/") })
        func read(_ change: (inout [String: Data], inout [String: Any]) -> Void) throws -> Sprite {
            var f = files
            var m = try JSONSerialization.jsonObject(with: f["manifest.json"]!) as! [String: Any]
            var t = m["tracing"] as! [String: Any]
            change(&f, &t)
            m["tracing"] = t
            f["manifest.json"] = try JSONSerialization.data(withJSONObject: m)
            return try SpriteFile.read { f[$0] }
        }
        #expect(throws: (any Error).self) { try read { _, t in t["file"] = "../../secret" } }
        #expect(throws: (any Error).self) { try read { f, _ in f[key] = nil } }
        #expect(throws: (any Error).self) { try read { f, _ in f[key] = Data("not an image".utf8) } }
        let wild = try #require(try read { _, t in t["x"] = 1e300; t["scale"] = -5; t["opacity"] = 99 }.tracing)
        #expect(Tracing.positionRange.contains(wild.x) && Tracing.scaleRange.contains(wild.scale) && wild.opacity == 1)
    }

    @Test func placementMathHolds() {
        let size = PixelSize(64, 48)
        var t = Tracing(image: Self.image(100, 50), name: "", fitting: size)
        #expect(t.width == 64 && t.height == 32 && t.x == 0 && t.y == 8)
        t.fill(size)
        #expect(abs(t.height - 48) < 1e-9 && abs(t.x + t.width / 2 - 32) < 1e-9)
        t.sourcePixelsPerPixel = 4
        #expect(abs(t.scale - 0.25) < 1e-12 && abs(t.x + t.width / 2 - 32) < 1e-9, "stays centred")
        let corner = (x: t.x + t.width, y: t.y + t.height)
        t.rescale(to: 0.7, about: corner)
        #expect(abs(t.x + t.width - corner.x) < 1e-9 && abs(t.y + t.height - corner.y) < 1e-9)
        t.sourcePixelsPerPixel = 0
        t.sourcePixelsPerPixel = .nan
        t.x = .nan
        #expect(t.scale == 0.7 && t.x.isFinite)
        t.rescale(to: 1e9, about: (0, 0))
        #expect(Tracing.scaleRange.contains(t.scale) && Tracing.positionRange.contains(t.x))
    }

    @Test func resizingTheCanvasKeepsItLinedUp() {
        var s = sample()
        let before = s.tracing!
        s.resizeCanvas(to: PixelSize(s.size.width + 10, s.size.height + 4), anchorX: 0.5, anchorY: 1)
        #expect(s.tracing!.x == before.x + 5 && s.tracing!.y == before.y + 4)
    }

    @Test func largeSourcesDecodeBounded() throws {
        let big = try TracingImage(data: TrueColorFormat.png.encode(IndexedBitmap(size: PixelSize(4096, 1024)).cgImage(palette: palette(2), transparent: false))!)
        let image = try #require(big.decoded())
        #expect(big.width == 4096 && image.width == 2048 && image.height == 512)
        #expect(Self.image(9, 7).decoded()?.width == 9, "small sources aren't enlarged")
    }
}

@Suite struct TileTests {
    let tw = PixelSize(8, 8)

    /// Two tile layers over a pixel layer, with flips, on a canvas that isn't a whole number of tiles.
    func sample(_ size: PixelSize = PixelSize(44, 29)) -> Sprite {
        var s = Sprite(size: size)
        s.addFrame(after: 0, duplicating: false)
        s.setCel(noise(size.width, size.height, colors: 5), for: CelKey(layer: s.layers[0].id, frame: s.frames[0].id))
        var seed: UInt64 = 3
        for _ in 0..<2 { s.addTileLayer(tileSize: tw) }
        for _ in 0..<5 { s.addTile() }
        for i in 1..<s.tileset!.count { seed += 1; s.setTile(i, noise(8, 8, colors: 9, seed: seed)) }
        for l in s.layers where l.isTiles {
            for f in s.frames {
                var m = s.map(CelKey(layer: l.id, frame: f.id))
                for y in 0..<m.size.height { for x in 0..<m.size.width { seed = seed &* 6364136223846793005 &+ 1; m[x, y] = TileCell(tile: Int(seed >> 40) % s.tileset!.count, flipX: seed >> 33 & 1 == 0, flipY: seed >> 34 & 1 == 0) } }
                s.setMap(m, for: CelKey(layer: l.id, frame: f.id))
            }
        }
        return s
    }

    /// The obvious per-pixel definition, to check the fast paths against.
    func slowFlatten(_ s: Sprite, _ f: Int) -> IndexedBitmap {
        var out = IndexedBitmap(size: s.size)
        for l in s.layers where l.isVisible {
            let key = CelKey(layer: l.id, frame: s.frames[f].id)
            for y in 0..<s.size.height { for x in 0..<s.size.width {
                var v: UInt8 = 0
                if l.isTiles, let set = s.tileset {
                    let c = s.map(key)[x / 8, y / 8]
                    v = set.tiles[c.tile][c.flipX ? 7 - x % 8 : x % 8, c.flipY ? 7 - y % 8 : y % 8]
                } else { v = s.cel(key)[x, y] }
                if v != 0 { out[x, y] = v }
            } }
        }
        return out
    }

    @Test func flatteningMatchesTheDefinition() throws {
        let s = sample()
        for f in s.frames.indices {
            #expect(s.flattened(frame: f) == slowFlatten(s, f))
            #expect(try SpriteReader(wrapper: SpriteFile.wrapper(for: s)).flattened(frame: f) == s.flattened(frame: f))
        }
        let image = ThumbnailRenderer.image(s.visibleContent(frame: 0), size: s.size, palette: s.palette, transparent: true, maxDimension: 88)
        #expect(image.dataProvider?.data as Data? == s.flattened(frame: 0).cgImage(palette: s.palette, transparent: true).dataProvider?.data as Data?)
    }

    @Test func editingATileChangesEveryCopy() {
        var s = sample()
        let before = s.flattened(frame: 0)
        var art = IndexedBitmap(size: tw)
        art.fill(art.bounds, with: 7)
        s.setTile(2, art)
        let after = s.flattened(frame: 0)
        #expect(after == slowFlatten(s, 0) && after != before)
    }

    @Test func documentsRoundTripAndAreStampedVersion3() throws {
        let s = sample()
        let files = try SpriteFile.files(for: s)
        #expect(try SpriteFile.read(wrapper: SpriteFile.wrapper(for: s)) == s)
        #expect(String(decoding: files["manifest.json"]!, as: UTF8.self).contains("\"version\" : 3"))
        #expect(try SpriteFile.files(for: Documents().sample()).keys.allSatisfy { !$0.hasPrefix("maps") && $0 != "tileset.png" })
    }

    @Test func sheetsHoldEveryTileAtAnySize() throws {
        for (w, h, n) in [(8, 8, 1), (8, 8, 17), (8, 8, 4096), (128, 128, 1024), (4, 128, 600), (128, 4, 900), (16, 24, 100)] {
            var set = Tileset(tileSize: PixelSize(w, h))
            while set.count < min(n, Tileset.maxCount(set.tileSize)) { set.append(noise(w, h, colors: 4, seed: UInt64(set.count))) }
            #expect(Tileset(sheet: set.sheet, tileSize: set.tileSize, count: set.count) == set, "\(w)x\(h) x\(n)")
        }
    }

    @Test func tooManyTilesIsRefusedNotCrashed() {
        var s = Sprite(size: PixelSize(256, 256))
        s.addTileLayer(tileSize: PixelSize(128, 128))
        while s.addTile() != nil {}
        #expect(s.tileset!.count == 1024 && s.tileset!.isFull)
        let key = CelKey(layer: s.layers[1].id, frame: s.frames[0].id)
        var m = s.map(key)
        m[0, 0] = TileCell(tile: 1)
        s.setMap(m, for: key)
        let fits = s.makeUnique(m.bounds, in: key)
        #expect(!fits)
        let before = s.content(key)!.expanded(s.size)
        var after = before
        after[200, 200] = 3
        #expect(s.drawingThrough(key, before: before, after: after) == nil)
    }

    @Test func hostileTileFilesAreRefused() throws {
        let files = try SpriteFile.files(for: sample())
        let map = try #require(files.keys.first { $0.hasPrefix("maps/") })
        let text = String(decoding: files[map]!, as: UTF8.self)
        func refused(_ change: (inout [String: Data]) -> Void) -> Bool {
            var f = files
            change(&f)
            do { _ = try SpriteFile.read { f[$0] }; return false } catch { return true }
        }
        for bad in ["", "1,2\n", text + "0,0,0,0,0,0\n", text.replacingOccurrences(of: ",", with: ",-"), text.replacingOccurrences(of: ",", with: ",x"),
                    text.replacingOccurrences(of: ",", with: ",9999999999999999999"), text.replacingOccurrences(of: ",", with: ",60000,").replacingOccurrences(of: "60000,", with: ""), "999,0,0,0,0,0\n" + text.split(separator: "\n").dropFirst().joined(separator: "\n")]
        where bad != text { #expect(refused { $0[map] = Data(bad.utf8) }, "\(bad.prefix(30))") }
        #expect(refused { $0["tileset.png"] = nil })
        #expect(refused { $0["tileset.png"] = PNG.encode(noise(16, 16, colors: 2), palette: palette(2), transparent: true) })
        let manifest = String(decoding: files["manifest.json"]!, as: UTF8.self)
        for (a, b) in [("\"isTiles\" : true", "\"isTiles\" : false"), ("\"tiles\" :", "\"nope\" :"), ("\"count\" : ", "\"count\" : 99"), ("\"count\" : ", "\"count\" : -"), ("\"file\" : \"", "\"file\" : \"..\\/")] {
            #expect(refused { $0["manifest.json"] = Data(manifest.replacingOccurrences(of: a, with: b).utf8) }, "\(a) -> \(b)")
        }
    }

    @Test func reorderingAndPaletteEditsKeepTheStageLookingTheSame() {
        let s = sample()
        for (a, b) in [(1, 4), (4, 1), (2, 3)] {
            var t = s
            t.moveTile(from: a, to: b)
            #expect(t.flattened(frame: 0) == s.flattened(frame: 0) && t != s)
            t.moveTile(from: b, to: a)
            #expect(t == s)
        }
        var p = s
        p.moveColor(from: 2, to: 6)
        #expect(p.flattened(frame: 0).pixels.map { p.palette[Int($0)] } == s.flattened(frame: 0).pixels.map { s.palette[Int($0)] })
        p.replacePalette(with: .dmg, mode: .matchColors)
        #expect(p.tileset!.tiles.allSatisfy { $0.pixels.allSatisfy { $0 < 4 } })
    }

    @Test func removingATileEmptiesItsCells() {
        var s = sample()
        let n = s.tileset!.count, used = s.tileUsage()[2]
        #expect(used > 0)
        s.removeTile(2)
        #expect(s.tileset!.count == n - 1 && s.flattened(frame: 0) == slowFlatten(s, 0))
        s.removeTile(0)
        #expect(s.tileset!.count == n - 1, "tile 0 can't be removed")
    }

    @Test func makeUniqueOnlyAffectsTheChosenCells() {
        var s = sample()
        let key = CelKey(layer: s.layers[1].id, frame: s.frames[0].id)
        let look = s.flattened(frame: 0), n = s.tileset!.count
        var m = s.map(key)
        m.fill(m.bounds, with: TileCell(tile: 1))
        m[1, 1] = TileCell(tile: 1, flipX: true)
        s.setMap(m, for: key)
        let before = s.flattened(frame: 0)
        #expect(look != before)
        let fits = s.makeUnique(PixelRect(x: 1, y: 1, width: 2, height: 1), in: key)
        #expect(fits)
        #expect(s.flattened(frame: 0) == before, "nothing looks different")
        #expect(s.tileset!.count == n + 1 && s.map(key)[1, 1] == TileCell(tile: n, flipX: true) && s.map(key)[2, 1] == TileCell(tile: n) && s.map(key)[0, 0].tile == 1)
    }

    @Test func drawingOnTheStageWritesThroughFlipsAndMakesTiles() throws {
        var s = Sprite(size: PixelSize(32, 16))
        s.addTileLayer(tileSize: tw)
        let key = CelKey(layer: s.layers[1].id, frame: s.frames[0].id)
        var m = s.map(key)
        m[0, 0] = TileCell(tile: 1)
        m[1, 0] = TileCell(tile: 1, flipX: true)
        m[2, 0] = TileCell(tile: 1, flipX: true, flipY: true)
        s.setMap(m, for: key)
        func draw(_ points: [(Int, Int)]) throws {
            let before = s.content(key)!.expanded(s.size)
            var after = before
            for (x, y) in points { after[x, y] = 5 }
            let (set, map) = try #require(s.drawingThrough(key, before: before, after: after))
            s.tileset = set
            s.setMap(map, for: key)
            for (x, y) in points { #expect(s.content(key)!.expanded(s.size)[x, y] == 5) }
        }
        try draw([(9, 2)]) // In the mirrored copy: one pixel from its left edge.
        let e = s.content(key)!.expanded(s.size)
        #expect(e[6, 2] == 5 && e[17, 5] == 5 && s.tileset!.tiles[1].pixels.filter { $0 == 5 }.count == 1)
        try draw([(6, 12), (9, 13), (30, 15)]) // Across three empty cells.
        #expect(s.tileset!.count == 5 && s.map(key)[0, 1].tile == 2 && s.map(key)[1, 1].tile == 3 && s.map(key)[3, 1].tile == 4)
    }

    @Test func importingTilesMatchesColors() {
        var a = sample(), b = sample()
        b.replacePalette(with: .gray, mode: .matchColors)
        let n = a.tileset!.count
        let added = a.importTiles(from: b.tileset!, palette: b.palette)
        #expect(added == n - 1)
        #expect(a.tileset!.count == 2 * n - 1 && a.tileset!.tiles.allSatisfy { $0.pixels.allSatisfy { Int($0) < a.palette.count } })
        let refused = a.importTiles(from: Tileset(tileSize: PixelSize(16, 16)), palette: .gray)
        #expect(refused == nil)
    }

    @Test func layerOperationsCarryMaps() {
        var s = sample()
        let look = s.flattened(frame: 0)
        let top = s.layers[2].id
        let copy = s.duplicateLayer(top)!
        #expect(s.map(CelKey(layer: copy, frame: s.frames[0].id)) == s.map(CelKey(layer: top, frame: s.frames[0].id)))
        s.removeLayer(copy)
        s.mergeDown(top)
        #expect(s.layers.count == 3, "tiles don't merge into tiles")
        s.rasterizeLayer(s.layers[1].id)
        #expect(s.flattened(frame: 0) == look && !s.layers[1].isTiles)
        s.mergeDown(top)
        #expect(s.layers.count == 2 && s.flattened(frame: 0) == look)
        s.addFrame(after: 0, duplicating: true)
        #expect(s.flattened(frame: 1) == look)
        #expect(Set(s.maps.keys).isSubset(of: Set(s.layers.flatMap { l in s.frames.map { CelKey(layer: l.id, frame: $0.id) } })))
    }

    @Test func resizingShiftsByWholeTiles() {
        let s = sample(PixelSize(32, 32))
        var t = s
        t.resizeCanvas(to: PixelSize(51, 47), anchorX: 0.5, anchorY: 1)
        let a = s.flattened(frame: 0), b = t.flattened(frame: 0)
        #expect(b.cropped(to: PixelRect(x: 8, y: 8, width: 32, height: 32)) == a, "pixel and tile layers move together")
        #expect(t.flattened(frame: 0) == slowFlatten(t, 0))
        var shrunk = s
        shrunk.resizeCanvas(to: PixelSize(5, 3), anchorX: 1, anchorY: 1)
        #expect(shrunk.flattened(frame: 0) == slowFlatten(shrunk, 0))
    }

    @Test func tileEditsAreCheapToUndo() {
        var a = Sprite(size: PixelSize(1024, 1024))
        a.addTileLayer(tileSize: tw)
        let key = CelKey(layer: a.layers[1].id, frame: a.frames[0].id)
        var b = a
        var m = b.map(key)
        m.fill(m.bounds, with: TileCell(tile: 1))
        b.setMap(m, for: key)
        let d = SpriteDelta(from: a, to: b)
        #expect(d.reverted(from: b) == a && d.applied(to: a) == b)
        #expect(d.byteCount < 4096)
    }
}

@Suite struct TileConversions {
    let tw = PixelSize(8, 8)

    /// A picture assembled from a few shapes, some mirrored, over two frames.
    func picture(_ size: PixelSize = PixelSize(64, 48)) -> Sprite {
        var s = Sprite(size: size)
        s.addFrame(after: 0, duplicating: false)
        let shapes = (1...4).map { noise(8, 8, colors: 6, seed: UInt64($0)) }
        var n = 0
        for f in s.frames {
            var b = IndexedBitmap(size: size)
            for y in stride(from: 0, to: size.height, by: 8) {
                for x in stride(from: 0, to: size.width, by: 8) {
                    n += 1
                    if n % 5 == 0 { continue }
                    var t = shapes[n % 4]
                    if n % 3 == 0 { t = t.flipped(horizontally: true) }
                    if n % 7 == 0 { t = t.flipped(horizontally: false) }
                    b.blit(t, at: PixelPoint(x, y))
                }
            }
            s.setCel(b, for: CelKey(layer: s.layers[0].id, frame: f.id))
        }
        return s
    }

    @Test(arguments: [PixelSize(64, 48), PixelSize(61, 45), PixelSize(5, 3)], [true, false])
    func isLossless(size: PixelSize, flips: Bool) throws {
        var s = picture(size)
        let look = s.frames.indices.map { s.flattened(frame: $0) }
        let c = try s.tileConversion(of: s.layers[0].id, tileSize: tw, matchingFlips: flips)
        s.convert(c)
        #expect(s.frames.indices.map { s.flattened(frame: $0) } == look)
        #expect(s.layers[0].isTiles && s.cels.isEmpty && s.tileset!.count == c.newTiles + 1)
        #expect(Set(s.tileset!.tiles).count == s.tileset!.count, "no duplicates")
        #expect(try SpriteFile.read(wrapper: SpriteFile.wrapper(for: s)) == s)
    }

    @Test func mirroredPiecesShareATile() throws {
        let s = picture()
        let with = try s.tileConversion(of: s.layers[0].id, tileSize: tw, matchingFlips: true)
        let without = try s.tileConversion(of: s.layers[0].id, tileSize: tw, matchingFlips: false)
        #expect(with.newTiles == 4 && with.mirrored > 0)
        #expect(without.newTiles == 16 && without.mirrored == 0)
        #expect(with.cells == without.cells && with.cells == 96 - 19)
    }

    @Test func symmetricalTilesAreNotMirrored() throws {
        var s = Sprite(size: PixelSize(16, 8))
        var b = IndexedBitmap(size: s.size)
        for x in [0, 8] { b.drawEllipse(PixelRect(x: x, y: 0, width: 8, height: 8), filled: true, index: 3) }
        s.setCel(b, for: CelKey(layer: s.layers[0].id, frame: s.frames[0].id))
        let c = try s.tileConversion(of: s.layers[0].id, tileSize: tw, matchingFlips: true)
        #expect(c.newTiles == 1 && c.mirrored == 0)
    }

    @Test func existingTilesAreReused() throws {
        var s = picture()
        s.addLayer()
        let top = s.layers[1].id
        for f in s.frames { s.setCel(s.cel(CelKey(layer: s.layers[0].id, frame: f.id)), for: CelKey(layer: top, frame: f.id)) }
        s.convert(try s.tileConversion(of: s.layers[0].id, tileSize: tw, matchingFlips: true))
        let again = try s.tileConversion(of: top, tileSize: PixelSize(16, 16), matchingFlips: true)
        #expect(again.newTiles == 0 && again.tiles == 4, "and the document's tile size wins")
        let look = s.flattened(frame: 1)
        s.convert(again)
        #expect(s.flattened(frame: 1) == look)
    }

    @Test func tooManyTilesIsRefusedWithNothingChanged() throws {
        var s = Sprite(size: PixelSize(1024, 1024))
        s.setCel(noise(1024, 1024, colors: 20), for: CelKey(layer: s.layers[0].id, frame: s.frames[0].id))
        #expect { try s.tileConversion(of: s.layers[0].id, tileSize: PixelSize(4, 4), matchingFlips: true) } throws: {
            if case TileConversion.Failure.tooMany(_, let limit) = $0 { limit == 4095 } else { false }
        }
        s.addTileLayer(tileSize: tw)
        #expect(throws: TileConversion.Failure.notPixels) { try s.tileConversion(of: s.layers[1].id, tileSize: PixelSize(8, 8), matchingFlips: true) }
    }

    @Test func blankLayersConvertToEmptyMaps() throws {
        var s = Sprite(size: PixelSize(16, 16))
        let c = try s.tileConversion(of: s.layers[0].id, tileSize: tw, matchingFlips: true)
        s.convert(c)
        #expect(c.cells == 0 && s.maps.isEmpty && s.tileset?.count == 1 && s.layers[0].isTiles)
        s.convert(c)
        #expect(s.layers.count == 1)
    }

    /// Rebuilds the picture from the exported files using only Tiled's published rules and
    /// Apple's PNG decoder.
    func rebuild(_ map: Data, _ png: Data) throws -> (w: Int, h: Int, rgba: [UInt8]) {
        let m = try #require(try JSONSerialization.jsonObject(with: map) as? [String: Any])
        func int(_ d: [String: Any], _ k: String) throws -> Int { try #require(d[k] as? Int, "\(k)") }
        let tw = try int(m, "tilewidth"), th = try int(m, "tileheight"), cols = try int(m, "width"), rows = try int(m, "height")
        let set = try #require((m["tilesets"] as? [[String: Any]])?.first)
        #expect(m["type"] as? String == "map" && m["orientation"] as? String == "orthogonal" && m["infinite"] as? Bool == false)
        let img = try systemDecode(png).rgba
        let iw = try int(set, "imagewidth"), ih = try int(set, "imageheight"), sc = try int(set, "columns"), first = try int(set, "firstgid")
        let listed = try int(set, "tilecount")
        #expect(img.count == iw * ih * 4 && sc * tw == iw && ih % th == 0 && listed == sc * (ih / th))
        let W = cols * tw, H = rows * th
        var out = [UInt8](repeating: 0, count: W * H * 4)
        for layer in try #require(m["layers"] as? [[String: Any]]) where layer["visible"] as? Bool == true {
            let data = try #require(layer["data"] as? [NSNumber]).map(\.uint32Value)
            #expect(data.count == cols * rows && layer["type"] as? String == "tilelayer")
            for (i, g) in data.enumerated() {
                let h = g & 0x8000_0000 != 0, v = g & 0x4000_0000 != 0, gid = Int(g & 0x0FFF_FFFF)
                if gid == 0 { continue }
                let local = gid - first
                for y in 0..<th { for x in 0..<tw {
                    let sx = local % sc * tw + (h ? tw - 1 - x : x), sy = local / sc * th + (v ? th - 1 - y : y)
                    let s = (sy * iw + sx) * 4, d = ((i / cols * th + y) * W + i % cols * tw + x) * 4
                    if img[s + 3] != 0 { for k in 0..<4 { out[d + k] = img[s + k] } }
                } }
            }
        }
        return (W, H, out)
    }

    @Test(arguments: [1, 3, 16, 999], [1, 2])
    func tiledExportRebuildsThePicture(columns: Int, scale: Int) throws {
        var s = TileTests().sample(PixelSize(48, 32))
        s.updateLayer(s.layers[2].id) { $0.isVisible = false; $0.name = "Ünï \"quoted\" / 🌱" }
        for f in s.frames.indices {
            let set = s.tileset!
            let png = PNG.encode(try #require(TileExport.sheet(set, columns: columns, scale: scale)), palette: s.palette, transparent: true)
            let map = try #require(try TileExport.tiledMap(s, frame: f, name: "n", imageName: "n.png", columns: columns, scale: scale))
            let got = try rebuild(map, png)
            var tilesOnly = s
            tilesOnly.updateLayer(s.layers[0].id) { $0.isVisible = false }
            #expect(got.rgba == expectedRGBA(tilesOnly.flattened(frame: f).scaled(by: scale), s.palette))
        }
    }

    @Test func exportRefusesPicturesThatAreTooBig() throws {
        var s = Sprite(size: PixelSize(256, 256))
        s.addTileLayer(tileSize: PixelSize(128, 128))
        while s.addTile() != nil {}
        #expect(TileExport.sheetSize(s.tileset!, columns: 16, scale: 1) == PixelSize(4096, 4096))
        #expect(TileExport.sheetSize(s.tileset!, columns: 16, scale: 2) == nil && TileExport.sheet(s.tileset!, columns: 16, scale: 2) == nil)
        #expect(try TileExport.tiledMap(s, frame: 0, name: "n", imageName: "n.png", columns: 16, scale: 2) == nil)
    }
}

@Suite struct IMJTests {
    /// Structure without the random IDs, which `.imj` doesn't carry.
    struct Shape: Equatable {
        let size: PixelSize, palette: Palette, transparent: Bool
        let layers: [String], frames: [Int]
        let cels: [[UInt8]?], maps: [String?], tileset: Tileset?
        let tracing: [String]?
        init(_ s: Sprite) {
            size = s.size; palette = s.palette; transparent = s.isIndexZeroTransparent
            layers = s.layers.map { "\($0.name)|\($0.isVisible)|\($0.isLocked)|\($0.isTiles)" }
            frames = s.frames.map(\.durationMS)
            let keys = s.layers.flatMap { l in s.frames.map { CelKey(layer: l.id, frame: $0.id) } }
            cels = keys.map { s.cels[$0]?.pixels }
            maps = keys.map { s.maps[$0]?.csv }
            tileset = s.tileset
            tracing = s.tracing.map { t in ["\(t.name)", "\(t.x)", "\(t.y)", "\(t.scale)", "\(t.opacity)", "\(t.isVisible)", "\(t.isAbove)", "\(t.image.data.hashValue)", "\(t.image.data.count)"] }
        }
    }

    typealias Chunk = (id: String, body: [UInt8])
    func chunks(_ d: Data) -> [Chunk] {
        let b = [UInt8](d)
        var out: [Chunk] = [], at = 12
        while at + 8 <= b.count {
            let n = b[(at + 4)..<(at + 8)].reduce(0) { $0 << 8 | Int($1) }
            out.append((String(decoding: b[at..<(at + 4)], as: UTF8.self), Array(b[(at + 8)..<(at + 8 + n)])))
            at += 8 + n + n % 2
        }
        return out
    }
    func form(_ cs: [Chunk]) -> Data {
        var body = Array("IMJ ".utf8)
        for c in cs {
            body += Array(c.id.utf8) + UInt32(c.body.count).bigEndianBytes + c.body
            if c.body.count % 2 == 1 { body.append(0) }
        }
        return Data(Array("FORM".utf8) + UInt32(body.count).bigEndianBytes + body)
    }

    func samples() -> [Sprite] {
        var odd = Documents().sample()
        for (i, ms) in [125, 10, 9999].enumerated() where i < odd.frames.count { odd.setDuration(ms, frame: i) }
        odd.addFrame(after: 1, duplicating: true)
        odd.setDuration(10000, frame: 2)
        var unicode = Tracings().sample()
        unicode.palette.name = "Ünïcode 🎨 – “quoted”"
        var tiles = TileTests().sample()
        tiles.isIndexZeroTransparent = false
        var big = Sprite(size: PixelSize(4096, 3))
        big.setCel(noise(4096, 3, colors: 24), for: CelKey(layer: big.layers[0].id, frame: big.frames[0].id))
        return [Sprite(size: PixelSize(1, 1)), Documents().sample(), odd, unicode, tiles, big, TileConversions().picture()]
    }

    @Test func packBitsMatchesApplesExample() throws {
        // Apple Technical Note TN1023: the canonical PackBits example.
        let unpacked: [UInt8] = [0xAA, 0xAA, 0xAA, 0x80, 0x00, 0x2A, 0xAA, 0xAA, 0xAA, 0xAA, 0x80, 0x00, 0x2A, 0x22,
                                 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA]
        let packed: [UInt8] = [0xFE, 0xAA, 0x02, 0x80, 0x00, 0x2A, 0xFD, 0xAA, 0x03, 0x80, 0x00, 0x2A, 0x22, 0xF7, 0xAA]
        var r = IMJ.Reader(packed)
        #expect(try IMJ.unpackBits(&r, count: unpacked.count) == unpacked && r.remaining == 0)
        #expect(IMJ.packBits(unpacked[...]) == packed, "and packs it the same way Apple's does")
    }

    @Test func packBitsRoundTripsAndStaysSmall() throws {
        var rng: UInt64 = 5
        for n in [1, 2, 3, 127, 128, 129, 130, 255, 256, 257, 1000, 4096] {
            for style in 0..<4 {
                let row = (0..<n).map { i -> UInt8 in
                    rng = rng &* 6364136223846793005 &+ 1442695040888963407
                    switch style { case 0: return UInt8(rng >> 56); case 1: return 7; case 2: return UInt8(i / 3 % 2); default: return UInt8(rng >> 62) }
                }
                let packed = IMJ.packBits(row[...])
                var r = IMJ.Reader(packed)
                #expect(try IMJ.unpackBits(&r, count: n) == row && r.remaining == 0)
                #expect(packed.count <= n + (n + 127) / 128)
            }
        }
    }

    @Test func everyKindOfDocumentRoundTrips() throws {
        for s in samples() {
            let back = try IMJ.decode(IMJ.encode(s))
            #expect(Shape(back) == Shape(s))
            #expect(back.frames.indices.allSatisfy { back.flattened(frame: $0) == s.flattened(frame: $0) })
        }
    }

    @Test func plainDocumentsStayPlain() {
        let ids = chunks(IMJ.encode(Documents().sample())).map(\.id)
        #expect(ids.prefix(4) == ["HEAD", "CLUT", "LAYR", "FRAM"])
        #expect(!ids.contains("UNAM") && !ids.contains("MSEC") && !ids.contains("TRAC"))
        #expect(chunks(IMJ.encode(samples()[3])).map(\.id).contains("UNAM"))
    }

    /// What Immij 1.0 would see: the newer chunks simply aren't there.
    @Test func anOldReaderGetsTheNearestEquivalent() throws {
        let s = samples()[3]
        let old = try IMJ.decode(form(chunks(IMJ.encode(s)).filter { !["UNAM", "MSEC", "TRAC"].contains($0.id) }))
        #expect(old.palette.name == "U\u{308}ni\u{308}code ? – “quoted”" || old.palette.name == "Ünïcode ? – “quoted”")
        #expect(old.tracing == nil && old.flattened(frame: 0) == s.flattened(frame: 0))
        let odd = samples()[2]
        let oldOdd = try IMJ.decode(form(chunks(IMJ.encode(odd)).filter { $0.id != "MSEC" }))
        #expect(oldOdd.frames.map(\.durationMS) == odd.frames.map { IMJ.milliseconds(IMJ.ticks($0.durationMS)) })
        // 125 ms is 7.5 ticks, which rounds to 8: 133 ms. 10 ms becomes one tick: 17 ms.
        #expect(oldOdd.frames.map(\.durationMS) == [133, 17, 10000])
    }

    /// An old editor renames a layer and retimes a frame without knowing UNAM and MSEC exist.
    @Test func staleNewerDataLosesToOlderEdits() throws {
        var s = samples()[3]
        s.updateLayer(s.layers[0].id) { $0.name = "Kåre 🌱" }
        s.setDuration(125, frame: 0)
        var cs = chunks(IMJ.encode(s))
        var renamed = s
        renamed.updateLayer(s.layers[0].id) { $0.name = "Old name" }
        renamed.palette.name = "Old palette"
        renamed.setDuration(200, frame: 0)
        let older = chunks(IMJ.encode(renamed))
        for id in ["LAYR", "FRAM", "CLUT"] {
            let i = cs.firstIndex { $0.id == id }!
            cs[i] = older.first { $0.id == id }!
        }
        #expect(cs.contains { $0.id == "UNAM" } && cs.contains { $0.id == "MSEC" })
        let back = try IMJ.decode(form(cs))
        #expect(back.layers[0].name == "Old name" && back.frames[0].durationMS == 200 && back.palette.name == "Old palette")
        #expect(back.layers[1].name == s.layers[1].name, "untouched names keep their Unicode")
    }

    /// Other tools wrote 16-bit colors that aren't exact multiples of 257.
    @Test func colorsFromOtherToolsRoundToTheNearestShade() throws {
        var cs = chunks(IMJ.encode(Sprite(size: PixelSize(1, 1), palette: Palette(name: "", colors: [RGB(0, 0, 0), RGB(0, 0, 0)]))))
        let i = cs.firstIndex { $0.id == "CLUT" }!
        // Index 1: 0x00FF, 0x8080 and 0xFF00 are 0.99, 128.0 and 254.01 in 8 bits, so 1, 128 and 254.
        // Cutting off the low byte instead would give 0, 128 and 255.
        cs[i].body = [0, 0, 2, 0, 0, 0, 0, 0, 0, 0x00, 0xFF, 0x80, 0x80, 0xFF, 0x00]
        #expect(try IMJ.decode(form(cs)).palette[1] == RGB(1, 128, 254))
    }

    @Test func unknownChunksAreSkipped() throws {
        var cs = chunks(IMJ.encode(samples()[4]))
        cs.insert(("ZZZZ", [1, 2, 3]), at: 2)
        cs.append(("abcd", []))
        #expect(Shape(try IMJ.decode(form(cs))) == Shape(samples()[4]))
    }

    @Test func badTracingsAreDroppedNotRefused() throws {
        var cs = chunks(IMJ.encode(samples()[3]))
        let i = cs.firstIndex { $0.id == "TRAC" }!
        cs[i].body = Array(cs[i].body.prefix(40)) + [0, 0, 0, 1, 2, 3]
        let back = try IMJ.decode(form(cs))
        #expect(back.tracing == nil && back.flattened(frame: 0) == samples()[3].flattened(frame: 0))
    }

    @Test func hostileFilesAreRefusedNotCrashed() throws {
        let good = [UInt8](IMJ.encode(samples()[4]))
        var rng: UInt64 = 9
        func r(_ n: Int) -> Int { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Int((rng >> 33) % UInt64(max(1, n))) }
        for n in stride(from: 0, to: good.count, by: max(1, good.count / 300)) { _ = try? IMJ.decode(Data(good.prefix(n))) }
        for _ in 0..<3000 {
            var b = good
            for _ in 0..<(1 + r(4)) { b[r(b.count)] = [0, 0xFF, 0x80, 0x7F, UInt8(r(256))][r(5)] }
            if let s = try? IMJ.decode(Data(b)) {
                #expect(s.cels.values.allSatisfy { $0.size == s.size && Int($0.pixels.max()!) < s.palette.count })
            }
        }
        #expect(throws: IMJ.Failure.notIMJ) { try IMJ.decode(Data("hello world!".utf8)) }
        var newer = chunks(IMJ.encode(samples()[0]))
        newer[0].body[1] = 2
        #expect(throws: IMJ.Failure.newer(2)) { try IMJ.decode(form(newer)) }
        // Many tiny chunks claiming a huge canvas: refused before unpacking any.
        var bomb = chunks(IMJ.encode(Sprite(size: PixelSize(4096, 4096))))
        let cel = [UInt8](repeating: 0, count: 4) + (0..<4096).flatMap { _ in [UInt8(0x81), 0, 0x81, 0] + [UInt8](repeating: 0, count: 0) }
        bomb += (0..<200).map { _ in (id: "CEL ", body: cel) }
        #expect(throws: IMJ.Failure.tooLarge) { try IMJ.decode(form(bomb)) }
    }

    /// The worked example in docs/IMJ.md must be exactly what the encoder writes.
    @Test func theSpecsExampleIsTheEncodersOutput() throws {
        var s = Sprite(size: PixelSize(2, 1), palette: Palette(name: "", colors: [RGB(0, 0, 0), RGB(255, 255, 255)]))
        s.updateLayer(s.layers[0].id) { $0.name = "A" }
        s.setCel(IndexedBitmap(size: s.size, pixels: [0, 1]), for: CelKey(layer: s.layers[0].id, frame: s.frames[0].id))
        let spec = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../docs/IMJ.md"), encoding: .utf8)
        let example = try #require(spec.components(separatedBy: "## Example").last?.components(separatedBy: "```")[1])
        let hex = example.split(separator: "\n").flatMap { line in
            line.split(separator: " ", omittingEmptySubsequences: true).prefix { $0.count == 2 && UInt8($0, radix: 16) != nil }
        }
        let encoded = [UInt8](IMJ.encode(s))
        #expect(hex.map { UInt8($0, radix: 16)! } == encoded, "spec: \\(hex.count) bytes, encoder: \(encoded.count): \(encoded.map { String(format: "%02X", $0) }.joined(separator: " "))")
        #expect(try IMJ.decode(Data(encoded)).cels.values.first?.pixels == [0, 1])
    }
}

/// Reference files for the classic C++ reader and writer, in classic/Tests/fixtures.
/// Run with IMMIJ_WRITE_FIXTURES=1 to write them; otherwise this checks they're still what the
/// Swift encoder writes, so a format change can't silently leave the C++ tests behind.
@Suite struct IMJFixtures {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../classic/Tests/fixtures")

    static func fnv(_ bytes: some Sequence<UInt8>) -> String {
        var h: UInt32 = 2166136261
        for b in bytes { h = (h ^ UInt32(b)) &* 16777619 }
        return String(format: "%08x", h)
    }

    /// What a document holds, in a form both languages can print identically.
    static func describe(_ s: Sprite) -> String {
        func hex(_ b: [UInt8]) -> String { b.isEmpty ? "-" : b.map { String(format: "%02x", $0) }.joined() }
        var out = ["size \(s.size.width) \(s.size.height)", "transparent \(s.isIndexZeroTransparent ? 1 : 0)",
                   "palette \(hex(IMJ.macRoman(s.palette.name))) \(s.palette.count)"]
        out += s.palette.colors.map { "color \($0.r) \($0.g) \($0.b)" }
        if let t = s.tileset { out.append("tiles \(t.tileSize.width) \(t.tileSize.height) \(t.count) \(fnv(t.tiles.flatMap(\.pixels)))") }
        out += s.layers.map { l in "layer \((l.isVisible ? 1 : 0) | (l.isLocked ? 2 : 0) | (l.isTiles ? 4 : 0)) \(hex(IMJ.macRoman(l.name)))" }
        out += s.frames.map { "frame \($0.durationMS)" }
        for (li, l) in s.layers.enumerated() {
            for (fi, f) in s.frames.enumerated() {
                let k = CelKey(layer: l.id, frame: f.id)
                if let c = s.cels[k] { out.append("cel \(li) \(fi) \(fnv(c.pixels))") }
                if let m = s.maps[k] {
                    let cells = (0..<m.size.height).flatMap { y in (0..<m.size.width).flatMap { x -> [UInt8] in
                        let c = m[x, y]
                        return UInt16(c.tile | (c.flipY ? 1 << 14 : 0) | (c.flipX ? 1 << 15 : 0)).bigEndianBytes
                    } }
                    out.append("map \(li) \(fi) \(fnv(cells))")
                }
            }
        }
        out += s.frames.indices.map { "flat \($0) \(fnv(s.flattened(frame: $0).pixels))" }
        out.append("tracing \(s.tracing == nil ? 0 : 1)")
        return out.joined(separator: "\n") + "\n"
    }

    /// Name, file, and whether re-saving it must give back exactly the same bytes.
    static func files() -> [(String, Data, Bool)] {
        let t = IMJTests(), s = t.samples()
        var out = zip(["one-pixel", "sample", "timing", "unicode", "tiles", "wide", "picture"], s).map { ($0, IMJ.encode($1), true) }
        // An older editor renamed a layer and retimed a frame without updating UNAM and MSEC.
        var timed = s[3]
        timed.setDuration(125, frame: 0)
        timed.setDuration(255, frame: 1)
        var stale = t.chunks(IMJ.encode(timed))
        var older = timed
        older.updateLayer(older.layers[0].id) { $0.name = "Old name" }
        older.setDuration(200, frame: 0)
        let o = t.chunks(IMJ.encode(older))
        for id in ["LAYR", "FRAM"] { stale[stale.firstIndex { $0.id == id }!] = o.first { $0.id == id }! }
        // Saving writes the corrected timing back, so the bytes change.
        out.append(("stale", t.form(stale), false))
        // A chunk from the future, odd-sized so it's padded: must survive a save.
        out.append(("unknown-chunk", t.form(t.chunks(IMJ.encode(s[4])) + [("ZZZZ", [1, 2, 3])]), true))
        // More than fits: 256 colors, 20 layers, 30 frames, each layer a band of stripes.
        var many = Sprite(size: PixelSize(160, 120), palette: Palette(name: "Many", colors: (0..<256).map {
            RGB(UInt8($0), UInt8(255 - $0), UInt8(($0 * 7) % 256))
        }))
        for _ in 0..<19 { many.addLayer() }
        for f in 0..<29 { many.addFrame(after: f, duplicating: false) }
        for (li, l) in many.layers.enumerated() {
            for f in [li % 30, (li * 7 + 3) % 30] {
                let pixels = (0..<(160 * 120)).map { i -> UInt8 in
                    let x = i % 160, y = i / 160
                    return y / 6 == li ? UInt8(1 + (x / 4 + li * 13 + f) % 255) : 0
                }
                many.setCel(IndexedBitmap(size: many.size, pixels: pixels), for: CelKey(layer: l.id, frame: many.frames[f].id))
            }
        }
        out.append(("many", IMJ.encode(many), true))
        // 16-bit colors another tool wrote: they round, so saving changes the bytes.
        var colors = t.chunks(IMJ.encode(Sprite(size: PixelSize(1, 1), palette: Palette(name: "", colors: [RGB(0, 0, 0), RGB(0, 0, 0)]))))
        colors[colors.firstIndex { $0.id == "CLUT" }!].body = [0, 0, 2, 0, 0, 0, 0, 0, 0, 0x00, 0xFF, 0x80, 0x80, 0xFF, 0x00]
        out.append(("colors", t.form(colors), false))
        return out
    }

    /// One file per rule in the spec, each broken (or bent) in one way.
    static func cases() -> [(String, Data)] {
        let t = IMJTests(), s = t.samples()
        typealias Chunks = [IMJTests.Chunk]
        let sample = t.chunks(IMJ.encode(s[1])), tiles = t.chunks(IMJ.encode(s[4])), unicode = t.chunks(IMJ.encode(s[3]))
        func edit(_ cs: Chunks, _ id: String, _ change: (inout [UInt8]) -> Void) -> Chunks {
            var cs = cs
            let i = cs.firstIndex { $0.id == id }!
            change(&cs[i].body)
            return cs
        }
        func u16(_ v: Int) -> [UInt8] { UInt16(v).bigEndianBytes }
        func head(_ cs: Chunks, at: Int, _ v: Int) -> Chunks { edit(cs, "HEAD") { $0.replaceSubrange((2 * at)..<(2 * at + 2), with: u16(v)) } }
        /// A tile map with one cell changed, repacked.
        func cell(_ v: Int) -> Chunks {
            edit(tiles, "TMAP") { body in
                var r = IMJ.Reader(body, from: 8)
                let cols = body[4] << 8 | body[5], rows = body[6] << 8 | body[7]
                var cells = (0..<Int(rows)).flatMap { _ in try! IMJ.unpackBits(&r, count: Int(cols) * 2) }
                cells.replaceSubrange(0..<2, with: u16(v))
                body = Array(body[0..<8]) + (0..<Int(rows)).flatMap { y in IMJ.packBits(cells[(y * Int(cols) * 2)..<((y + 1) * Int(cols) * 2)]) }
            }
        }
        let size = s[1].size, firstCel = sample.first { $0.id == "CEL " }!
        let blankRows = (0..<size.height).flatMap { _ in IMJ.packBits([UInt8](repeating: 0, count: size.width)[...]) }
        let tileLayer = s[4].layers.firstIndex { $0.isTiles }!, pixelLayer = s[4].layers.firstIndex { !$0.isTiles }!
        var list: [(String, Chunks)] = [
            ("head-not-first", [sample[1], sample[0]] + sample.dropFirst(2)),
            ("two-heads", sample + [sample[0]]),
            ("two-palettes", sample + [sample[1]]),
            ("no-layers-chunk", sample.filter { $0.id != "LAYR" }),
            ("two-cels-one-place", sample + [firstCel]),
            ("blank-cel", edit(sample, "CEL ") { $0 = Array($0[0..<4]) + blankRows }),
            ("cel-past-the-layers", sample + [("CEL ", u16(s[1].layers.count) + u16(0) + blankRows)]),
            ("cel-past-the-frames", sample + [("CEL ", u16(0) + u16(s[1].frames.count) + blankRows)]),
            ("cel-row-too-long", edit(sample, "CEL ") { $0 = Array($0[0..<4]) + [0x81, 0] + Array($0[4...]) }),
            ("cel-cut-short", edit(sample, "CEL ") { $0.removeLast(3) }),
            ("missing-color", edit(sample, "CEL ") { $0 = Array($0[0..<4]) + IMJ.packBits([UInt8](repeating: UInt8(s[1].palette.count), count: size.width)[...]) + Array(blankRows.dropFirst(IMJ.packBits([UInt8](repeating: 0, count: size.width)[...]).count)) }),
            ("cel-on-a-tile-layer", tiles + [("CEL ", u16(tileLayer) + u16(0) + (0..<s[4].size.height).flatMap { _ in IMJ.packBits([UInt8](repeating: 1, count: s[4].size.width)[...]) })]),
            ("map-on-a-pixel-layer", edit(tiles, "TMAP") { $0.replaceSubrange(0..<2, with: u16(pixelLayer)) }),
            ("map-without-tiles", sample + [tiles.first { $0.id == "TMAP" }!]),
            ("map-wrong-size", edit(tiles, "TMAP") { $0.replaceSubrange(4..<6, with: u16(Int($0[4]) << 8 + Int($0[5]) + 1)) }),
            ("map-reserved-bit", cell(0x1001)),
            ("map-flipped-empty-cell", cell(0x8000)),
            ("map-missing-tile", cell(s[4].tileset!.count)),
            ("map-flipped-tile", cell(0xC001)),
            ("tile-layer-without-tiles", edit(sample, "LAYR") { $0[1] |= 4 }),
            ("tiles-without-tileset", tiles.filter { $0.id != "TSET" }),
            ("tileset-without-tiles", sample + [tiles.first { $0.id == "TSET" }!, tiles.first { $0.id == "TSET" }!]),
            ("tile-missing-color", edit(tiles, "TSET") { $0 = Array($0[0..<2]) + IMJ.packBits([UInt8](repeating: 255, count: s[4].tileset!.tileSize.width)[...]) + Array($0[(2 + IMJ.packBits(s[4].tileset!.tiles[1].pixels[0..<s[4].tileset!.tileSize.width]).count)...]) }),
            ("tile-count-zero", edit(tiles, "TSET") { $0.replaceSubrange(0..<2, with: u16(0)) }),
            ("tile-size-3", head(tiles, at: 6, 3)),
            ("tile-size-129", head(tiles, at: 7, 129)),
            ("tile-size-half", head(head(tiles, at: 6, 0), at: 7, 8)),
            ("width-0", head(sample, at: 1, 0)),
            ("height-4097", head(sample, at: 2, 4097)),
            ("no-frames", head(sample, at: 4, 0)),
            ("version-0", head(sample, at: 0, 0)),
            ("version-2", head(sample, at: 0, 2)),
            ("no-colors", edit(sample, "CLUT") { $0.replaceSubrange((Int($0[0]) + 1)..<(Int($0[0]) + 3), with: u16(0)) }),
            ("colors-257", edit(sample, "CLUT") { $0.replaceSubrange((Int($0[0]) + 1)..<(Int($0[0]) + 3), with: u16(257)) }),
            ("frame-0-ticks", edit(sample, "FRAM") { $0.replaceSubrange(0..<2, with: u16(0)) }),
            ("frame-601-ticks", edit(sample, "FRAM") { $0.replaceSubrange(0..<2, with: u16(601)) }),
            ("frame-600-ticks", edit(sample, "FRAM") { $0.replaceSubrange(0..<2, with: u16(600)) }),
            ("timing-wrong-length", sample + [("MSEC", u16(125))]),
            ("timing-out-of-range", sample + [("MSEC", s[1].frames.flatMap { _ in u16(5) })]),
            ("two-timings", sample + [("MSEC", s[1].frames.flatMap { _ in u16(100) }), ("MSEC", s[1].frames.flatMap { _ in u16(100) })]),
            ("names-with-extra-bytes", edit(unicode, "UNAM") { $0 += [0, 0] }),
            ("names-one-short", edit(unicode, "UNAM") { b in
                var r = IMJ.Reader(b)
                for _ in 0..<s[3].layers.count { _ = try! r.utf8() }
                b = Array(b[0..<r.at])
            }),
            ("two-name-chunks", unicode + [unicode.first { $0.id == "UNAM" }!]),
            ("two-tracings", unicode + [unicode.first { $0.id == "TRAC" }!]),
            ("bad-tracing", edit(unicode, "TRAC") { $0 = Array($0.prefix(40)) }),
        ]
        // Damage to the outer structure.
        let plain = t.form(sample)
        var cases = list.map { ($0.0, t.form($0.1)) }
        cases.append(("bytes-after-the-form", plain + [1, 2, 3]))
        cases.append(("form-too-long", Data(plain.prefix(4)) + Data(UInt32(plain.count - 7).bigEndianBytes) + plain.dropFirst(8)))
        cases.append(("chunk-too-long", Data(plain.prefix(16)) + Data(UInt32(10_000).bigEndianBytes) + plain.dropFirst(20)))
        cases.append(("not-imj", Data("FORMxxxxAIFF".utf8) + plain.dropFirst(12)))
        // The last chunk odd and unpadded: the length says where it ends, so it still reads.
        let odd = t.form(sample + [("ZZZZ", [7])])
        cases.append(("last-chunk-unpadded", Data(odd.prefix(4)) + Data(UInt32(odd.count - 9).bigEndianBytes) + odd.dropFirst(8).dropLast()))
        list.removeAll()
        return cases
    }

    static func outcome(_ data: Data) -> String {
        do { return "ok " + fnv(Array(describe(try IMJ.decode(data)).utf8)) }
        catch let e as IMJ.Failure {
            switch e { case .notIMJ: return "not-imj"; case .newer: return "newer"; case .damaged: return "damaged"; case .tooLarge: return "too-large" }
        } catch { return "error" }
    }

    /// Damaged copies of the tile sample: what Swift makes of each, for the C++ reader to match.
    static func damage() -> String {
        let base = [UInt8](IMJ.encode(IMJTests().samples()[4]))
        var lines = ["# base tiles.imj; each line: edits, then error or ok and a hash of the description"]
        func outcome(_ b: [UInt8]) -> String { (try? IMJ.decode(Data(b))).map { "ok " + fnv(Array(describe($0).utf8)) } ?? "error" }
        for n in stride(from: 0, to: base.count, by: 37) { lines.append("cut \(n) \(outcome(Array(base.prefix(n))))") }
        var rng: UInt64 = 1997
        func r(_ n: Int) -> Int { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Int((rng >> 33) % UInt64(n)) }
        for _ in 0..<600 {
            var b = base
            var edits: [String] = []
            for _ in 0..<(1 + r(3)) {
                // Mostly the structure at the front, where damage is most interesting.
                let at = r(2) == 0 ? r(min(400, b.count)) : r(b.count), v = [0, 0xFF, 0x80, 0x7F, 1, r(256)][r(6)]
                b[at] = UInt8(v)
                edits.append("\(at):\(v)")
            }
            lines.append("set \(edits.joined(separator: ",")) \(outcome(b))")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    @Test func fixturesMatchTheSwiftEncoder() throws {
        let write = ProcessInfo.processInfo.environment["IMMIJ_WRITE_FIXTURES"] != nil
        if write { try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true) }
        var manifest = ""
        var expected: [(String, Data)] = []
        for (name, data, exact) in Self.files() {
            manifest += "\(name) \(exact ? "exact" : "canonical")\n"
            expected.append(("\(name).imj", data))
            expected.append(("\(name).txt", Data(Self.describe(try IMJ.decode(data)).utf8)))
        }
        expected.append(("manifest.txt", Data(manifest.utf8)))
        var cases = ""
        for (name, data) in Self.cases() {
            cases += "\(name) \(Self.outcome(data))\n"
            expected.append(("case-\(name).imj", data))
        }
        expected.append(("cases.txt", Data(cases.utf8)))
        expected.append(("damage.txt", Data(Self.damage().utf8)))
        for (file, data) in expected {
            let url = Self.folder.appending(path: file)
            if write { try data.write(to: url) }
            #expect(try Data(contentsOf: url) == data, "\(file) is out of date: run with IMMIJ_WRITE_FIXTURES=1")
        }
    }
}

/// Reference results of the drawing rules, for the classic C++ port: classic/Tests/fixtures/drawing.txt.
/// Like IMJFixtures, IMMIJ_WRITE_FIXTURES=1 writes it and otherwise this checks it's current.
@Suite struct DrawingFixtures {
    struct RNG {
        var state: UInt64
        mutating func next(_ n: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(n))
        }
        mutating func range(_ lo: Int, _ hi: Int) -> Int { lo + next(hi - lo + 1) }
    }

    /// A bitmap both languages fill the same way: few values, so fills have shapes to follow.
    static func bitmap(_ w: Int, _ h: Int, seed: UInt64) -> IndexedBitmap {
        var r = RNG(state: seed)
        return IndexedBitmap(size: PixelSize(w, h), pixels: (0..<(w * h)).map { _ in UInt8(r.next(3)) })
    }

    static func hash(_ points: [PixelPoint]) -> String {
        IMJFixtures.fnv(points.flatMap { UInt16(truncatingIfNeeded: $0.x).bigEndianBytes + UInt16(truncatingIfNeeded: $0.y).bigEndianBytes })
    }

    static func lines() -> String {
        var r = RNG(state: 42), out = ["# op args = fnv; see TestDrawing.cpp"]
        func clip() -> (String, PixelRect?) {
            guard r.next(3) == 0 else { return ("-", nil) }
            let c = PixelRect(x: r.range(-4, 20), y: r.range(-4, 20), width: r.range(0, 24), height: r.range(0, 24))
            return ("\(c.x),\(c.y),\(c.width),\(c.height)", c)
        }
        for _ in 0..<150 {
            let a = PixelPoint(r.range(-20, 40), r.range(-20, 40)), b = PixelPoint(r.range(-20, 40), r.range(-20, 40))
            out.append("line \(a.x) \(a.y) \(b.x) \(b.y) = \(hash(Raster.line(a, b)))")
        }
        for _ in 0..<150 {
            // A freehand path, as the editor builds one: lines between pointer positions.
            var path = [PixelPoint(r.range(0, 30), r.range(0, 30))], moves: [String] = []
            for _ in 0..<r.range(1, 30) {
                let p = r.next(4) == 0 ? PixelPoint(r.range(0, 30), r.range(0, 30)) : PixelPoint(path.last!.x + r.range(-2, 2), path.last!.y + r.range(-2, 2))
                path += Raster.line(path.last!, p).dropFirst()
            }
            moves = path.map { "\($0.x),\($0.y)" }
            out.append("perfect \(moves.joined(separator: " ")) = \(hash(Raster.pixelPerfect(path)))")
        }
        for _ in 0..<150 {
            let w = r.range(1, 24), h = r.range(1, 24), seed = UInt64(r.next(1_000_000)), brush = r.range(1, 9), index = UInt8(r.range(0, 5))
            let (c, cr) = clip()
            let pts = (0..<r.range(1, 6)).map { _ in PixelPoint(r.range(-6, w + 6), r.range(-6, h + 6)) }
            var b = bitmap(w, h, seed: seed)
            b.stamp(pts, brush: brush, index: index, clip: cr)
            out.append("stamp \(w) \(h) \(seed) \(brush) \(index) \(c) \(pts.map { "\($0.x),\($0.y)" }.joined(separator: " ")) = \(IMJFixtures.fnv(b.pixels))")
        }
        for shape in ["rect", "ellipse"] {
            for _ in 0..<200 {
                let w = r.range(1, 40), h = r.range(1, 40), seed = UInt64(r.next(1_000_000)), index = UInt8(r.range(0, 5)), filled = r.next(2) == 1
                let (c, cr) = clip()
                let rect = PixelRect(x: r.range(-10, w), y: r.range(-10, h), width: r.range(0, 50), height: r.range(0, 50))
                var b = bitmap(w, h, seed: seed)
                if shape == "rect" { b.drawRectangle(rect, filled: filled, index: index, clip: cr) } else { b.drawEllipse(rect, filled: filled, index: index, clip: cr) }
                out.append("\(shape) \(w) \(h) \(seed) \(rect.x),\(rect.y),\(rect.width),\(rect.height) \(filled ? 1 : 0) \(index) \(c) = \(IMJFixtures.fnv(b.pixels))")
            }
        }
        for _ in 0..<200 {
            let w = r.range(1, 40), h = r.range(1, 40), seed = UInt64(r.next(1_000_000)), index = UInt8(r.range(0, 3)), contiguous = r.next(3) != 0
            let (c, cr) = clip()
            let p = PixelPoint(r.range(-2, w + 1), r.range(-2, h + 1))
            var b = bitmap(w, h, seed: seed)
            b.floodFill(from: p, index: index, contiguous: contiguous, clip: cr)
            out.append("fill \(w) \(h) \(seed) \(p.x),\(p.y) \(index) \(contiguous ? 1 : 0) \(c) = \(IMJFixtures.fnv(b.pixels))")
        }
        // Fills inside a selection that holds the starting pixel, in both modes.
        for _ in 0..<120 {
            let w = r.range(4, 40), h = r.range(4, 40), seed = UInt64(r.next(1_000_000)), index = UInt8(r.range(0, 3)), contiguous = r.next(2) == 0
            let p = PixelPoint(r.range(0, w - 1), r.range(0, h - 1))
            let c = PixelRect(x: p.x - r.range(0, 6), y: p.y - r.range(0, 6), width: r.range(1, 12), height: r.range(1, 12))
            var b = bitmap(w, h, seed: seed)
            b.floodFill(from: p, index: index, contiguous: contiguous, clip: c)
            out.append("fill \(w) \(h) \(seed) \(p.x),\(p.y) \(index) \(contiguous ? 1 : 0) \(c.x),\(c.y),\(c.width),\(c.height) = \(IMJFixtures.fnv(b.pixels))")
        }
        return out.joined(separator: "\n") + "\n"
    }

    @Test func drawingFixtureIsCurrent() throws {
        let url = IMJFixtures.folder.appending(path: "drawing.txt"), text = Data(Self.lines().utf8)
        if ProcessInfo.processInfo.environment["IMMIJ_WRITE_FIXTURES"] != nil { try text.write(to: url) }
        #expect(try Data(contentsOf: url) == text, "drawing.txt is out of date: run with IMMIJ_WRITE_FIXTURES=1")
    }
}

/// Layer and frame edits, for the classic C++ editor to replay: classic/Tests/fixtures/structure.txt
/// gives the file's bytes (as a hash) after every step. Also macroman.txt, how each Mac OS Roman
/// byte reads as Unicode. IMMIJ_WRITE_FIXTURES=1 writes them; otherwise this checks they're current.
@Suite struct StructureFixtures {
    static func macRoman() -> String {
        (0...255).map { b in IMJ.string(macRoman: [UInt8(b)]).utf8.map { String(format: "%02x", $0) }.joined() }.joined(separator: "\n") + "\n"
    }

    static func structure() -> String {
        var r = DrawingFixtures.RNG(state: 1997)
        var out = ["# file op args... = fnv of the .imj after the op; see TestEditor.cpp"]
        let t = IMJTests(), s = t.samples()
        let names = ["Sky", "Ünder", "Back ground", "Ink & Paint", "Café", "Layer 2", "Œuvre", String(repeating: "x", count: 252)]
        for (file, start) in [("sample", s[1]), ("unicode", s[3]), ("tiles", s[4])] {
            var sprite = start, layer = sprite.layers.count - 1, frame = 0
            out.append("file \(file)")
            func hash() -> String { IMJFixtures.fnv([UInt8](IMJ.encode(sprite))) }
            for _ in 0..<140 {
                let n = sprite.layers.count
                var line: String
                switch r.next(13) {
                case 0:
                    let id = sprite.addLayer(above: sprite.layers[layer].id)
                    line = "addlayer \(layer)"
                    layer = sprite.layerIndex(id)!
                case 1:
                    line = "duplayer \(layer)"
                    sprite.duplicateLayer(sprite.layers[layer].id)
                    layer += 1
                case 2:
                    guard n > 1 else { continue }
                    line = "deletelayer \(layer)"
                    let next = layer > 0 ? layer - 1 : 0
                    sprite.removeLayer(sprite.layers[layer].id)
                    layer = next
                case 3:
                    guard layer > 0, !sprite.layers[layer - 1].isTiles, sprite.layers[(layer - 1)...layer].allSatisfy({ $0.isVisible && !$0.isLocked }) else { continue }
                    line = "merge \(layer)"
                    sprite.mergeDown(sprite.layers[layer].id)
                    layer -= 1
                case 4:
                    let to = r.next(n)
                    line = "movelayer \(layer) \(to)"
                    sprite.moveLayer(sprite.layers[layer].id, to: to)
                    layer = to
                case 5:
                    let i = r.next(n), visible = r.next(4) != 0, locked = r.next(3) == 0
                    line = "flags \(i) \((visible ? 1 : 0) | (locked ? 2 : 0))"
                    sprite.updateLayer(sprite.layers[i].id) { $0.isVisible = visible; $0.isLocked = locked }
                case 6:
                    let i = r.next(n), name = names[r.next(names.count)]
                    line = "rename \(i) \(IMJ.macRoman(name).map { String(format: "%02x", $0) }.joined())"
                    sprite.updateLayer(sprite.layers[i].id) { $0.name = name }
                case 7, 8:
                    let dup = r.next(2) == 1
                    line = "addframe \(frame) \(dup ? 1 : 0)"
                    frame = sprite.addFrame(after: frame, duplicating: dup)
                case 9:
                    guard sprite.frames.count > 1 else { continue }
                    line = "deleteframe \(frame)"
                    sprite.removeFrame(at: frame)
                    frame = min(frame, sprite.frames.count - 1)
                case 10:
                    let to = r.next(sprite.frames.count)
                    line = "moveframe \(frame) \(to)"
                    sprite.moveFrame(from: frame, to: to)
                    frame = to
                case 11:
                    let ms = [10, 17, 100, 125, 133, 250, 1000, 9999, 10000][r.next(9)]
                    line = "duration \(frame) \(ms)"
                    sprite.setDuration(ms, frame: frame)
                default:
                    guard r.next(3) == 0 else { continue }
                    let ms = [16, 50, 120][r.next(3)]
                    line = "durationall \(ms)"
                    for i in sprite.frames.indices { sprite.setDuration(ms, frame: i) }
                }
                out.append("\(line) = \(hash())")
            }
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// Palette edits: colors changed, added, removed (pixels go to the nearest color) and
    /// reordered (pixels follow), and index 0's transparency.
    static func palette() -> String {
        var r = DrawingFixtures.RNG(state: 1984)
        var out = ["# file op args... = fnv of the .imj after the op; see TestEditor.cpp"]
        let s = IMJTests().samples()
        for (file, start) in [("sample", s[1]), ("tiles", s[4]), ("picture", s[6])] {
            var sprite = start
            out.append("file \(file)")
            for _ in 0..<120 {
                let n = sprite.palette.count
                var line: String
                switch r.next(5) {
                case 0:
                    let i = r.next(n), c = RGB(UInt8(r.next(256)), UInt8(r.next(256)), UInt8(r.next(256)))
                    line = "color \(i) \(c.r) \(c.g) \(c.b)"
                    sprite.palette[i] = c
                case 1:
                    guard n < Palette.maxCount else { continue }
                    let from = r.next(n)
                    line = "addcolor \(from)"
                    sprite.palette.append(sprite.palette[from])
                case 2:
                    guard n > 2 else { continue }
                    let i = r.range(1, n - 1)
                    line = "removecolor \(i)"
                    sprite.removeColor(at: i)
                case 3:
                    guard n > 2 else { continue }
                    let from = r.range(1, n - 1), to = r.range(1, n - 1)
                    guard from != to else { continue }
                    line = "movecolor \(from) \(to)"
                    sprite.moveColor(from: from, to: to)
                default:
                    let on = r.next(2) == 1
                    line = "transparent \(on ? 1 : 0)"
                    sprite.isIndexZeroTransparent = on
                }
                out.append("\(line) = \(IMJFixtures.fnv([UInt8](IMJ.encode(sprite))))")
            }
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// New sprites, as File > New makes them, and canvas resizes: the tracing moves with the art,
    /// and with tiles everything shifts by whole tiles.
    static func canvas() -> String {
        var out = ["# new <palette> <w> <h> = fnv of the .imj; or file, then resize w h anchorX anchorY = fnv"]
        for (i, p) in Palette.builtIns.enumerated() {
            for (w, h) in [(1, 1), (32, 32), (160, 144), (4096, 7)] {
                out.append("new \(i) \(w) \(h) = \(IMJFixtures.fnv([UInt8](IMJ.encode(Sprite(size: PixelSize(w, h), palette: p)))))")
            }
        }
        var r = DrawingFixtures.RNG(state: 2024)
        let s = IMJTests().samples()
        let anchors = [0.0, 0.5, 1.0]
        for (file, start) in [("sample", s[1]), ("tiles", s[4]), ("unicode", s[3]), ("picture", s[6])] {
            var sprite = start
            out.append("file \(file)")
            for _ in 0..<40 {
                let w = r.range(1, 80), h = r.range(1, 80), ax = anchors[r.next(3)], ay = anchors[r.next(3)]
                sprite.resizeCanvas(to: PixelSize(w, h), anchorX: ax, anchorY: ay)
                out.append("resize \(w) \(h) \(ax) \(ay) = \(IMJFixtures.fnv([UInt8](IMJ.encode(sprite))))")
            }
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// Replacing the palette, keeping index numbers or matching colors, with palettes of every
    /// size from 1 to 256 and names Mac OS Roman can and can't hold.
    static func replace() -> String {
        var r = DrawingFixtures.RNG(state: 1999)
        var out = ["# file, then replace keep|match <name as UTF-8 hex> <colors as hex> = fnv of the .imj"]
        let names = ["Sweetie 16", "Café", "日本の色", "🎨", "", "Grayscale 16", "a\u{2014}b"]
        let s = IMJTests().samples()
        for (file, start) in [("sample", s[1]), ("tiles", s[4]), ("unicode", s[3]), ("picture", s[6])] {
            var sprite = start
            out.append("file \(file)")
            for _ in 0..<40 {
                let n = r.next(8) == 0 ? 256 : r.next(6) == 0 ? 1 : r.range(1, 40)
                var colors = (0..<n).map { _ in RGB(UInt8(r.next(256)), UInt8(r.next(256)), UInt8(r.next(256))) }
                // Some colors exactly as they were, so matches tie and land exactly.
                for i in 0..<min(n, sprite.palette.count) where r.next(3) == 0 { colors[i] = sprite.palette[r.next(sprite.palette.count)] }
                let p = Palette(name: names[r.next(names.count)], colors: colors), match = r.next(2) == 1
                sprite.replacePalette(with: p, mode: match ? .matchColors : .keepIndices)
                out.append("replace \(match ? "match" : "keep") \(PaletteTextFixtures.hex(Array(p.name.utf8))) \(PaletteTextFixtures.hex(colors.flatMap { [$0.r, $0.g, $0.b] })) = \(IMJFixtures.fnv([UInt8](IMJ.encode(sprite))))")
            }
        }
        return out.joined(separator: "\n") + "\n"
    }

    @Test func structureFixturesAreCurrent() throws {
        for (name, text) in [("structure.txt", Self.structure()), ("macroman.txt", Self.macRoman()), ("palette.txt", Self.palette()),
                             ("canvas.txt", Self.canvas()), ("replace.txt", Self.replace())] {
            let url = IMJFixtures.folder.appending(path: name), data = Data(text.utf8)
            if ProcessInfo.processInfo.environment["IMMIJ_WRITE_FIXTURES"] != nil { try data.write(to: url) }
            #expect(try Data(contentsOf: url) == data, "\(name) is out of date: run with IMMIJ_WRITE_FIXTURES=1")
        }
    }
}

/// Palette files from other tools as PaletteText.parse reads them, its exports, and Mac OS Roman
/// for palette names, so classic Immij's PaletteText.cpp can match them byte for byte.
/// IMMIJ_WRITE_FIXTURES=1 writes palettetext.txt; otherwise this checks it's current.
@Suite struct PaletteTextFixtures {
    static func hex(_ b: [UInt8]) -> String { b.isEmpty ? "-" : b.map { String(format: "%02x", $0) }.joined() }

    static func result(_ data: [UInt8], fallback: String) -> String {
        do {
            let p = try PaletteText.parse(Data(data), fallbackName: fallback)
            return "ok \(hex(Array(p.name.utf8))) \(hex(p.colors.flatMap { [$0.r, $0.g, $0.b] }))"
        } catch PaletteText.Failure.tooMany(let n) {
            return "toomany \(n)"
        } catch {
            return "unrecognised"
        }
    }

    typealias RNG = DrawingFixtures.RNG
    static func pick<T>(_ r: inout RNG, _ a: [T]) -> T { a[r.next(a.count)] }

    static let spaces = [" ", " ", " ", "  ", "\t", " \t ", "\u{A0}", "\u{3000}", "\u{2003}", "\u{202F}"]
    static let newlines = ["\n", "\n", "\n", "\r\n", "\r", "\u{2028}", "\u{85}", "\u{0B}", "\u{0C}", "\u{2029}"]
    static let names = ["Sweetie 16", "Pico", "Café Olé", "日本の色", "Ünïcödé ✨", "  ", "Name: nested", "🎨 Art", "x", "Endesga\t32", "a\u{A0}b"]
    static let oddNumbers = ["007", "+5", "-0", "-1", "", "256", "300", "12a", "\u{663}", "1.5", "0x10", "99999999999999999999", "٠", "+", "-", "00255"]

    static func number(_ r: inout RNG) -> String { r.next(12) == 0 ? pick(&r, oddNumbers) : String(r.next(256)) }

    static func triple(_ r: inout RNG) -> String {
        let sep = pick(&r, spaces)
        var tokens = [number(&r), number(&r), number(&r)]
        if r.next(15) == 0 { tokens.removeLast() }
        if r.next(3) == 0 { tokens.append(pick(&r, ["Untitled", "#123456", "Black Cat", "9", "\t#ABCDEF"])) }
        let lead = r.next(6) == 0 ? pick(&r, spaces) : "", trail = r.next(6) == 0 ? pick(&r, spaces) : ""
        return lead + tokens.joined(separator: sep) + trail
    }

    static func count(_ r: inout RNG) -> Int { r.next(6) == 0 ? (r.next(2) == 0 ? r.range(254, 262) : r.range(300, 340)) : r.range(0, 20) }

    static func gpl(_ r: inout RNG) -> [String] {
        var lines = [pick(&r, ["GIMP Palette", "GIMP Palette", "GIMP Palette", " GIMP Palette\t", "GIMP palette", "\u{A0}GIMP Palette", "GIMP Palette "])]
        let nameLines = ["Name: \(pick(&r, names))", "Name:\(pick(&r, names))", "Name:   \(pick(&r, names))  ", "Name:", "name: lower", "Name: \(pick(&r, names))"]
        if r.next(4) != 0 { lines.append(pick(&r, nameLines)) }
        if r.next(2) == 0 { lines.append(pick(&r, ["Columns: 8", "Columns: 16", "Columns:0"])) }
        if r.next(2) == 0 { lines.append(pick(&r, ["#", "# comment", "#12 34 56"])) }
        for _ in 0..<count(&r) {
            lines.append(triple(&r))
            if r.next(20) == 0 { lines.append(pick(&r, ["", "   ", "\t", "# note", pick(&r, nameLines)])) }
        }
        return lines
    }

    static func jasc(_ r: inout RNG) -> [String] {
        let n = count(&r)
        var lines = [pick(&r, ["JASC-PAL", "JASC-PAL", "JASC-PAL", " JASC-PAL ", "jasc-pal"]), "0100", String(n)]
        if r.next(8) == 0 { lines.remove(at: r.range(1, 2)) }
        for _ in 0..<n {
            lines.append(triple(&r))
            if r.next(25) == 0 { lines.append(pick(&r, ["", "  ", "garbage"])) }
        }
        return lines
    }

    static func hexColor(_ r: inout RNG) -> String {
        let digits = String(format: "%02x%02x%02x", r.next(256), r.next(256), r.next(256))
        return pick(&r, ["#" + digits, digits, "#" + digits.uppercased(), digits.uppercased(), "  #" + digits + " ", "\u{A0}" + digits])
    }

    static func hexList(_ r: inout RNG) -> [String] {
        var lines: [String] = []
        for _ in 0..<max(1, count(&r)) {
            lines.append(hexColor(&r))
            if r.next(12) == 0 { lines.append(pick(&r, ["; comment", ";", "", "  ", " ; indented"])) }
            if r.next(40) == 0 { lines.append(pick(&r, ["#abc", "abcdefg", "#GGHHII", "# aabbcc", "aabbcc ; note", "0xaabbcc", "##aabbcc", "aabbc", "aab\u{A0}bcc"])) }
        }
        return lines
    }

    static func jsonString(_ r: inout RNG, _ s: String) -> String {
        var out = "\""
        for c in s.unicodeScalars {
            switch c {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\t": out += r.next(2) == 0 ? "\\t" : "\\u0009"
            case "é": out += r.next(2) == 0 ? "\\u00e9" : "é"
            case "🎨": out += r.next(2) == 0 ? "\\ud83c\\udfa8" : "🎨"
            case "/": out += r.next(2) == 0 ? "\\/" : "/"
            default: out.unicodeScalars.append(c)
            }
        }
        return out + "\""
    }

    static func json(_ r: inout RNG) -> String {
        let ws = { (r: inout RNG) in pick(&r, ["", "", " ", "\n", "\t", "\r\n", "  \n  "]) }
        let n = r.next(10) == 0 ? pick(&r, [0, 257, 256]) : r.range(1, 20)
        var colors: [String] = []
        for _ in 0..<n {
            let odd = r.next(30) == 0
            let color = odd ? pick(&r, [" #a1b2c3", "#12345", "a1b2c3\u{A0}"]) : hexColor(&r)
            colors.append(jsonString(&r, color))
        }
        if r.next(25) == 0, !colors.isEmpty { colors[0] = pick(&r, ["12", "null", "[]", "\"#zzzzzz\""]) }
        var members: [String] = []
        let jsonNames: [String] = names + ["a/b", "line\nbreak", "q\"uote", "back\\slash", "tab\there"]
        if r.next(20) != 0 {
            let value: String = r.next(25) == 0 ? "5" : jsonString(&r, pick(&r, jsonNames))
            let a = ws(&r), b = ws(&r)
            members.append("\"name\"" + a + ":" + b + value)
        }
        if r.next(20) != 0 {
            var items: [String] = []
            for c in colors { let a = ws(&r), b = ws(&r); items.append(a + c + b) }
            let a = ws(&r), b = ws(&r)
            members.append("\"colors\"" + a + ":" + b + "[" + items.joined(separator: ",") + "]")
        }
        for _ in 0..<r.next(3) {
            members.append(pick(&r, ["\"version\": 1", "\"tags\": [\"a\", {\"b\": null}]", "\"ok\": true", "\"n\": -1.5e3", "\"o\": {}", "\"s\": \"\\u0041\"", "\"z\": 0.25", "\"f\": false"]))
        }
        for i in 0..<members.count { let j = r.next(members.count); members.swapAt(i, j) }
        let w1 = ws(&r), w2 = ws(&r), w3 = ws(&r), w4 = ws(&r), w5 = ws(&r)
        var text: String = w1 + "{" + w2
        text += members.joined(separator: "," + w3)
        text += w4 + "}" + w5
        switch r.next(30) {
        case 0: text = text.replacingOccurrences(of: "]", with: ",]")
        case 1: text += "x"
        case 2: text = "[" + text + "]"
        case 3: text = text.replacingOccurrences(of: "\"name\"", with: "'name'")
        case 4: text = "// palette\n" + text
        case 5: text = text.replacingOccurrences(of: "Pico", with: "Pi\tco")
        case 6: text = text.replacingOccurrences(of: "\"version\": 1", with: "\"version\": 01")
        case 7: text = text.replacingOccurrences(of: "true", with: "True")
        default: break
        }
        return text
    }

    static let badUTF8: [[UInt8]] = [[0xFF], [0xC0, 0x80], [0xED, 0xA0, 0x80], [0xE2, 0x82], [0x80], [0xF4, 0x90, 0x80, 0x80], [0xC3]]

    static func file(_ r: inout RNG) -> [UInt8] {
        var bytes: [UInt8]
        switch r.next(9) {
        case 0, 1: bytes = Array(join(&r, gpl(&r)).utf8)
        case 2, 3: bytes = Array(join(&r, jasc(&r)).utf8)
        case 4, 5: bytes = Array(join(&r, hexList(&r)).utf8)
        case 6, 7: bytes = Array(json(&r).utf8)
        default: bytes = (0..<r.next(24)).map { _ in UInt8(pick(&r, [r.next(256), 0x0A, 0x20, 0x30 + r.next(10), 0x61 + r.next(6), 0x23])) }
        }
        if r.next(30) == 0 { bytes = [0xEF, 0xBB, 0xBF] + bytes }
        if r.next(30) == 0 { bytes.insert(contentsOf: pick(&r, badUTF8), at: r.next(bytes.count + 1)) }
        if r.next(12) == 0, !bytes.isEmpty {
            for _ in 0..<r.range(1, 3) {
                switch r.next(3) {
                case 0: bytes.remove(at: r.next(bytes.count))
                case 1: bytes.insert(pick(&r, [0x0A, 0x0D, 0x20, 0x09, 0x23, 0x3B, 0x30, 0x7B, 0x22, 0x00]), at: r.next(bytes.count + 1))
                default: bytes[r.next(bytes.count)] = UInt8(r.range(0x20, 0x7E))
                }
                if bytes.isEmpty { break }
            }
        }
        return bytes
    }

    static func join(_ r: inout RNG, _ lines: [String]) -> String {
        let mixed = r.next(6) == 0, nl = pick(&r, newlines)
        var text = ""
        for (i, line) in lines.enumerated() { text += line + (i == lines.count - 1 && r.next(3) == 0 ? "" : mixed ? pick(&r, newlines) : nl) }
        return text
    }

    static let handPicked: [String] = [
        "", "\n", "GIMP Palette", "GIMP Palette\n", "GIMP Palette\nName: Only a name\n", "GIMP Palette\n0 0 0",
        "JASC-PAL\n0100\n1\n255 0 0\n", "JASC-PAL\n255 0 0\n0 255 0\n1 2 3\n", "#FFFFFF", "ffffff\n000000",
        "; only a comment", "{\"name\":\"J\",\"colors\":[\"#010203\"]}", "{\"name\":\"J\",\"colors\":[]}", "{}", "[]", "123456",
        "{\"colors\":[\"#010203\"],\"name\":\"\"}", "  {\"name\":\"J\",\"colors\":[\"010203\"]}  ", "{\"name\":\"J\",\"colors\":[\"\u{A0}#010203\"]}",
        "{\"name\":\"tab\there\",\"colors\":[\"#010203\"]}", "{\"name\":\"\\ud800\",\"colors\":[\"#010203\"]}", "{\"name\":\"J\",\"name\":\"K\",\"colors\":[\"#010203\"]}",
        "GIMP Palette\r\nName: CRLF\r\n1 2 3\r\n", "GIMP Palette\rName: CR\r1 2 3\r", "\u{FEFF}GIMP Palette\n1 2 3", "\u{FEFF}#010203",
        "GIMP Palette\nName: a\nName: b\n1 2 3", "GIMP Palette\nName:\t\u{A0}spaced\u{3000}\n1 2 3", "GIMP Palette\n-0 +0 00\n", "GIMP Palette\n1\u{85}2 3\n4 5 6",
        "#0a0B0c\n;\n  ; x\n#0D0e0F", "#01020\n", "GIMP Palette\n\u{663} 1 1\n2 2 2", "GIMP Palette\n1 2 3\u{2028}4 5 6", "GIMP Palette\u{2029}1 2 3",
        "{\"name\":\"J\",\"colors\":[\"#010203\"]}\n", "{\"name\":\"J\",\"colors\":[\"#010203\"],}", "{\"name\":\"\\u0000\",\"colors\":[\"#010203\"]}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"], \"x\": 1e400}", "{\"name\":\"J\",\"colors\":[\"#010203\"], \"x\": -0}", "{\"name\":\"J\",\"colors\":[\"#010203\"], \"x\": 1.}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"], \"x\": .5}", "{\"name\":\"J\",\"colors\":[\"#010203\"], \"x\": [1,]}", "{\"name\":\"J\",\"colors\":[\"#010203\"]}\u{0}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"] \"x\":1}", "{\"name\":\"J\" , \"colors\" : [ \"#010203\" , \"#040506\" ] }", "{\"name\":\"\\x41\",\"colors\":[\"#010203\"]}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":01}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":-01}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":1e}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":1e+}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":1E5}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":1.e5}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":+1}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":-}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":0x10}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":Infinity}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":NaN}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":-Infinity}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":1.5.5}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":00}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":-.5}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":1_000}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":{\"b\":1,}}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":[,]}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":[1,,2]}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":{,}}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":null}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":nul}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":true }", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\\u00\"}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\\uD83C\\uDFA8\"}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\u{7F}\"}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\u{1F}\"}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\\a\"}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\\U0041\"}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":[1 2]}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":{\"a\" 1}}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":{\"a\":}}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":-0.0e-0}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":1e05}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":0.0000}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":123456789012345678901234567890}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":[]}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":{}}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\\ud83c\"}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\\ud83c\\u0041\"}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\u{FEFF}\"}", "{\"name\":\"J\",\"colors\":[\"#010203\"],\"x\":\"\\udfa8\\ud83c\"}",
        "\u{FEFF}{\"name\":\"J\",\"colors\":[\"#010203\"]}", "{\"name\":null,\"colors\":[\"#010203\"]}", "{\"name\":\"J\",\"colors\":[\"#010203\",null]}",
        "{\"na\\u006de\":\"K\",\"colors\":[\"#010203\"]}", "\"#010203\"", "{\"name\":\"J\",\"colors\":[\"#010203\"],,}",
        "{,\"name\":\"J\",\"colors\":[\"#010203\"]}", "{\"name\":\"J\",\u{C}\"colors\":[\"#010203\"]}", "{\"name\":\"J\",\u{A0}\"colors\":[\"#010203\"]}",
        "{\"name\":\"J\",\"colors\":[\"#010203\",]  ,  }", "{\"name\":\"J\",\"colors\":[\"#010203\"]}{}", "{\"name\":\"J\",\"colors\":[\"#010203\"]} ,",
        "{\"colors\":[\"#010203\"],\"name\":\"A\",\"name\":5}", "{\"colors\":[\"#010203\"],\"colors\":5,\"name\":\"A\"}", "{\"name\":\"\\udfa8\\ud83c\",\"colors\":[\"#010203\"]}",
        "{\"name\":\"\\ud83c\",\"colors\":[\"#010203\"]}", "{\"name\":\"J\",\"colors\":[\"#010203\"]}\u{A}\u{A}", "{\"name\":\"J\",\"colors\":[\"#010203\"]}\u{B}",
        "{\"name\":\"J\",\"colors\":[\"#010203\"]}\u{2028}", "\u{FEFF}\u{FEFF}#010203", "#010203\u{FEFF}",
        " \u{FEFF}#010203", "\u{FEFF}\u{A}#010203", "{\"name\":\"J\",\"colors\":[\" #010203\u{9}\"]}",
        "{\"name\":\"J\",\"colors\":[\"#010203 \u{3000}\"]}", "GIMP Palette\u{A}1 2 3 \u{301}", "GIMP Palette\u{A}1\u{A0}\u{301} 2 3",
        "GIMP Palette\u{A}1 2 3\u{D}\u{A}\u{D}\u{A}", "JASC-PAL\u{A}\u{A}0100\u{A}\u{A}1\u{A}1 2 3",
    ]

    static func cases() -> String {
        var r = RNG(state: 1986)
        var out = ["# parse <file as hex> <fallback name as UTF-8 hex> = ok <name> <colors> | toomany <n> | unrecognised",
                   "# gpl|hexlist <name> <colors> = <file as hex>; roman <code point> = <Mac OS Roman bytes>, for every code point Mac OS Roman holds"]
        let fallbacks = ["Sweetie", "my palette", "Café", "палитра", ""]
        for text in handPicked { out.append("parse \(hex(Array(text.utf8))) \(hex(Array("hand".utf8))) = \(result(Array(text.utf8), fallback: "hand"))") }
        for _ in 0..<2000 {
            let bytes = file(&r), fallback = pick(&r, fallbacks)
            out.append("parse \(hex(bytes)) \(hex(Array(fallback.utf8))) = \(result(bytes, fallback: fallback))")
        }
        for _ in 0..<60 {
            let colors = (0..<r.range(1, 40)).map { _ in RGB(UInt8(r.next(256)), UInt8(r.next(256)), UInt8(r.next(256))) }
            let p = Palette(name: pick(&r, names), colors: colors), args = "\(hex(Array(p.name.utf8))) \(hex(colors.flatMap { [$0.r, $0.g, $0.b] }))"
            out.append("gpl \(args) = \(hex(Array(PaletteText.gpl(p).utf8)))")
            out.append("hexlist \(args) = \(hex(Array(PaletteText.hexList(p).utf8)))")
        }
        // Library files, as PaletteLibrary.save writes them, with names that need escaping.
        let odd = ["a/b", "q\"uote", "back\\slash", "tab\there", "line\nbreak", "\u{0}\u{1}\u{1F}\u{7F}", "\r\u{8}\u{C}", "é🎨", "\u{2028}\u{2029}", "<&>", ""]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        for i in 0..<40 {
            let colors = (0..<(i == 0 ? 256 : r.range(1, 12))).map { _ in RGB(UInt8(r.next(256)), UInt8(r.next(256)), UInt8(r.next(256))) }
            let p = Palette(name: i < odd.count ? odd[i] : pick(&r, names), colors: colors)
            out.append("json \(hex(Array(p.name.utf8))) \(hex(colors.flatMap { [$0.r, $0.g, $0.b] })) = \(hex([UInt8](try! encoder.encode(p))))")
        }
        for v in 0...0x2FFFF where !(0xD800...0xDFFF).contains(v) {
            let bytes = IMJ.macRoman(String(Unicode.Scalar(UInt32(v))!))
            if bytes != [0x3F] || v == 0x3F { out.append("roman \(String(format: "%04x", v)) = \(hex(bytes))") }
        }
        return out.joined(separator: "\n") + "\n"
    }

    @Test func fixturesAreCurrent() throws {
        let url = IMJFixtures.folder.appending(path: "palettetext.txt"), data = Data(Self.cases().utf8)
        if ProcessInfo.processInfo.environment["IMMIJ_WRITE_FIXTURES"] != nil { try data.write(to: url) }
        #expect(try Data(contentsOf: url) == data, "palettetext.txt is out of date: run with IMMIJ_WRITE_FIXTURES=1")
    }
}

/// Exports, for the classic C++ port: classic/Tests/fixtures/export.txt. Each line hashes what
/// one export writes. Deflate isn't byte-for-byte between implementations, so a PNG gives two
/// hashes: its chunks without the compressed data, and the data inflated. True-color files come
/// from ImageIO, so they're hashed as the RGBA they decode to (transparent pixels all zero).
/// IMMIJ_WRITE_FIXTURES=1 writes it; otherwise this checks it's current.
@Suite struct ExportFixtures {
    static func fnv(_ b: some Sequence<UInt8>) -> String { IMJFixtures.fnv(b) }

    /// Chunk types and data with IDAT and fdAT data left out (fdAT keeps its sequence number),
    /// then everything those chunks held, inflated, in order.
    static func png(_ data: Data) -> String {
        let b = [UInt8](data)
        var chunks: [UInt8] = [], inflated: [UInt8] = []
        var pos = 8
        func u32(_ at: Int) -> Int { b[at..<(at + 4)].reduce(0) { $0 << 8 | Int($1) } }
        // Every frame is the whole image: rows of filter byte and packed pixels.
        let width = u32(16), height = u32(20), depth = Int(b[24])
        let expected = ((width * depth + 7) / 8 + 1) * height
        func inflate(_ z: [UInt8]) -> [UInt8] { Zlib.decompress(z, expected: expected)! }
        while pos + 12 <= b.count {
            let length = u32(pos), type = Array(b[(pos + 4)..<(pos + 8)]), body = Array(b[(pos + 8)..<(pos + 8 + length)])
            chunks += type
            switch String(decoding: type, as: UTF8.self) {
            case "IDAT": inflated += inflate(body)
            case "fdAT": chunks += body.prefix(4); inflated += inflate(Array(body.dropFirst(4)))
            default: chunks += body
            }
            pos += 12 + length
        }
        return "\(fnv(chunks)) \(fnv(inflated))"
    }

    /// What a true-color export holds, as cgImage(palette:transparent:) draws it.
    static func rgba(_ b: IndexedBitmap, _ p: Palette, transparent: Bool) -> [UInt8] {
        b.pixels.flatMap { v -> [UInt8] in
            if v == 0 && transparent { return [0, 0, 0, 0] }
            let c = Int(v) < p.count ? p[Int(v)] : RGB(255, 0, 255)
            return [c.r, c.g, c.b, 255]
        }
    }

    /// The RGBA ImageIO reads back from a file, with transparent pixels zeroed.
    static func decoded(_ data: Data) -> [UInt8] {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!, image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        let w = image.width, h = image.height
        var out = [UInt8](repeating: 0, count: w * h * 4)
        out.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setBlendMode(.copy)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return out
    }

    static func cases() -> String {
        let s = IMJTests().samples()
        var out = ["# per file: png|apng|gif|rgba <scale>, sheet <layout> <columns> <spacing> <margin> <scale>, tiles <columns> <scale>, tiled <columns> <scale> <frame>, csv <frame> <layer>; then hashes, or too-large"]
        let files = zip(["one-pixel", "sample", "timing", "unicode", "tiles", "wide", "picture"], s)
        for (file, sprite) in files {
            let name = file == "unicode" ? "Café/☕ \"x\"\\" : file
            out.append("file \(file) \(PaletteTextFixtures.hex(Array(name.utf8)))")
            let p = sprite.palette, t = sprite.isIndexZeroTransparent
            func valid(_ scale: Int) -> Bool { PixelSize(sprite.size.width * scale, sprite.size.height * scale).isValid }
            for scale in [1, 3] {
                guard valid(scale) else { out.append("png \(scale) too-large"); continue }
                out.append("png \(scale) " + png(PNG.encode(sprite.flattened(frame: 0).scaled(by: scale), palette: p, transparent: t)))
            }
            let frames = { (scale: Int) in sprite.frames.indices.map { (sprite.flattened(frame: $0).scaled(by: scale), sprite.frames[$0].durationMS) } }
            for scale in [1, 2] {
                guard valid(scale) else { out += ["apng \(scale) too-large", "gif \(scale) too-large", "rgba \(scale) too-large"]; continue }
                out.append("apng \(scale) " + png(PNG.encodeAnimated(frames(scale), palette: p, transparent: t)))
                out.append("gif \(scale) " + fnv(GIF.encode(frames(scale), palette: p, transparent: t)))
                let b = sprite.flattened(frame: 0).scaled(by: scale), expected = rgba(b, p, transparent: t)
                for f in [TrueColorFormat.png, .tiff] {
                    let d = f.encode(b.cgImage(palette: p, transparent: t))!
                    precondition(decoded(d) == expected, "ImageIO's \(f) doesn't hold the pixels expected")
                }
                out.append("rgba \(scale) " + fnv(expected))
            }
            let layouts: [(SpriteSheet.Layout, Int, Int, Int, Int)] = [(.horizontal, 4, 0, 0, 1), (.vertical, 4, 1, 2, 2), (.grid, 3, 2, 1, 1), (.grid, 64, 0, 5, 3)]
            for (layout, columns, spacing, margin, scale) in layouts {
                let o = SpriteSheet.Options(layout: layout, columns: columns, spacing: spacing, margin: margin)
                let head = "sheet \(layout.rawValue) \(columns) \(spacing) \(margin) \(scale) "
                let size = SpriteSheet.sheetSize(frame: sprite.size, count: sprite.frames.count, options: o)
                guard let sheet = SpriteSheet(sprite, options: o), PixelSize(size.width * scale, size.height * scale).isValid else {
                    out.append(head + "too-large"); continue
                }
                let json = try! sheet.json(sprite: sprite, name: name, imageName: name + ".png", scale: scale)
                out.append(head + png(PNG.encode(sheet.image.scaled(by: scale), palette: p, transparent: t)) + " " + fnv(json))
            }
            guard let set = sprite.tileset else { continue }
            for (columns, scale) in [(16, 1), (3, 2), (1, 1)] {
                guard let picture = TileExport.sheet(set, columns: columns, scale: scale) else { out.append("tiles \(columns) \(scale) too-large"); continue }
                out.append("tiles \(columns) \(scale) " + png(PNG.encode(picture, palette: p, transparent: t)))
                for f in sprite.frames.indices {
                    let map = try! TileExport.tiledMap(sprite, frame: f, name: name, imageName: name + "_tiles.png", columns: columns, scale: scale)!
                    out.append("tiled \(columns) \(scale) \(f) " + fnv(map))
                }
            }
            for f in sprite.frames.indices {
                for (i, l) in sprite.layers.filter(\.isTiles).enumerated() {
                    out.append("csv \(f) \(i) " + fnv(Data(sprite.map(CelKey(layer: l.id, frame: sprite.frames[f].id)).csv.utf8)))
                }
            }
        }
        return out.joined(separator: "\n") + "\n"
    }

    @Test func exportFixturesAreCurrent() throws {
        let url = IMJFixtures.folder.appending(path: "export.txt"), data = Data(Self.cases().utf8)
        if ProcessInfo.processInfo.environment["IMMIJ_WRITE_FIXTURES"] != nil { try data.write(to: url) }
        #expect(try Data(contentsOf: url) == data, "export.txt is out of date: run with IMMIJ_WRITE_FIXTURES=1")
    }
}
