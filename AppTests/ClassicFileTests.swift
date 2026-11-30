import Foundation
import ImmijCore
import Testing
import UniformTypeIdentifiers
@testable import Immij

/// The modern app opens and saves the classic app's .imj files as ordinary documents.
@Suite struct ClassicFileTests {
    static let fixtures = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../classic/Tests/fixtures")

    @Test func theTypeIsRegistered() {
        #expect(UTType(filenameExtension: "imj") == .immijClassic)
        #expect(SpriteDocument.readableContentTypes.contains(.immijClassic) && SpriteDocument.writableContentTypes.contains(.immijClassic))
    }

    @Test func everyClassicFixtureOpens() throws {
        for name in ["sample", "tiles", "unicode", "picture", "many", "stale"] {
            let data = try Data(contentsOf: Self.fixtures.appending(path: "\(name).imj"))
            let sprite = try SpriteDocument.read(FileWrapper(regularFileWithContents: data), type: .immijClassic)
            #expect(IMJ.encode(sprite) == IMJ.encode(try IMJ.decode(data)), "\(name)")
        }
        #expect(throws: IMJ.Failure.notIMJ) {
            try SpriteDocument.read(FileWrapper(regularFileWithContents: Data("not a sprite".utf8)), type: .immijClassic)
        }
    }

    /// Saving as .imj writes the file the classic app would, typed and created for the Finder.
    @Test func savingWritesATypedClassicFile() throws {
        let data = try Data(contentsOf: Self.fixtures.appending(path: "unicode.imj"))
        let sprite = try IMJ.decode(data)
        let folder = FileManager.default.temporaryDirectory.appending(path: "imj-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Unicode.imj")
        try SpriteDocument.classicFile(sprite).write(to: url, options: [], originalContentsURL: nil)
        #expect(try Data(contentsOf: url) == IMJ.encode(sprite))
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attributes[.hfsTypeCode] as? NSNumber)?.uint32Value == 0x494D_4A64)   // 'IMJd'
        #expect((attributes[.hfsCreatorCode] as? NSNumber)?.uint32Value == 0x494D_4D4A) // 'IMMJ'
        // And everything a modern document holds comes back: the tracing, names in Unicode.
        let back = try SpriteDocument.read(FileWrapper(url: url), type: .immijClassic)
        #expect(back.tracing?.image.data == sprite.tracing?.image.data && back.palette.name == sprite.palette.name)
    }

    /// Palette > Load From File takes the palette of a classic sprite too.
    @Test @MainActor func paletteLoadsFromAClassicSprite() throws {
        let url = Self.fixtures.appending(path: "unicode.imj")
        #expect(try PaletteLibrary.load(from: url) == IMJ.decode(Data(contentsOf: url)).palette)
        #expect(PaletteExport.importTypes.contains(.immijClassic))
    }
}
