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
        let image = ThumbnailRenderer.image(s.visibleCels(frame: 0), size: s.size, palette: s.palette, transparent: true, maxDimension: 88)
        let full = s.flattened(frame: 0).cgImage(palette: s.palette, transparent: true)
        #expect(image.dataProvider?.data as Data? == full.dataProvider?.data as Data?)
        let big = Sprite(size: PixelSize(4096, 16))
        let t = ThumbnailRenderer.image(big.visibleCels(frame: 0), size: big.size, palette: big.palette, transparent: true, maxDimension: 88)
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
