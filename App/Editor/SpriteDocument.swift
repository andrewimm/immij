import ImmijCore
import SwiftUI
import Synchronization
import UniformTypeIdentifiers

extension UTType {
    static let immijSprite = UTType(exportedAs: "dev.immij.sprite", conformingTo: .package)
    /// The single-file format the classic Mac OS Immij reads and writes. It holds everything a
    /// package does, so it's a document type like any other: open one, save as one.
    static let immijClassic = UTType(exportedAs: "dev.immij.imj", conformingTo: .data)
}

/// SwiftUI may snapshot and write from any thread, so this holds just a locked copy of the
/// sprite. The main-actor `Editor` owns editing and pushes each committed change here.
final class SpriteDocument: ReferenceFileDocument {
    static let readableContentTypes: [UTType] = [.immijSprite, .immijClassic]
    static let writableContentTypes: [UTType] = [.immijSprite, .immijClassic]

    private struct State: Sendable {
        var sprite: Sprite
        var saves = 0
        var awaitingSetup: Bool
    }
    private let state: Mutex<State>
    private let celCache = CelCache()

    /// A blank document, which asks for its size and palette when first shown.
    init() {
        state = Mutex(State(sprite: Sprite(size: PixelSize(32, 32)), awaitingSetup: true))
    }

    init(sprite: Sprite) {
        state = Mutex(State(sprite: sprite, awaitingSetup: false))
    }

    init(configuration: ReadConfiguration) throws {
        let sprite = try Self.read(configuration.file, type: configuration.contentType)
        state = Mutex(State(sprite: sprite, awaitingSetup: false))
    }

    static func read(_ file: FileWrapper, type: UTType) throws -> Sprite {
        guard type.conforms(to: .immijClassic) else { return try SpriteFile.read(wrapper: file) }
        guard let data = file.regularFileContents else { throw IMJ.Failure.notIMJ }
        return try IMJ.decode(data)
    }

    /// An .imj file, typed and created as the classic app's own, so a copy carried to an old Mac
    /// opens with a double-click.
    static func classicFile(_ sprite: Sprite) -> FileWrapper {
        let file = FileWrapper(regularFileWithContents: IMJ.encode(sprite))
        func code(_ s: String) -> NSNumber { NSNumber(value: s.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }) }
        // The wrapper refuses attributes without a type and permissions, raising rather than throwing.
        var attributes = file.fileAttributes
        attributes[FileAttributeKey.type.rawValue] = FileAttributeType.typeRegular.rawValue
        attributes[FileAttributeKey.posixPermissions.rawValue] = attributes[FileAttributeKey.posixPermissions.rawValue] ?? NSNumber(value: 0o644)
        attributes[FileAttributeKey.hfsTypeCode.rawValue] = code(IMJ.fileType)
        attributes[FileAttributeKey.hfsCreatorCode.rawValue] = code(IMJ.creator)
        file.fileAttributes = attributes
        return file
    }

    func snapshot(contentType: UTType) throws -> Sprite {
        state.withLock { $0.saves += 1; return $0.sprite }
    }

    func fileWrapper(snapshot: Sprite, configuration: WriteConfiguration) throws -> FileWrapper {
        if configuration.contentType.conforms(to: .immijClassic) { return Self.classicFile(snapshot) }
        return try SpriteFile.wrapper(for: snapshot, cache: celCache)
    }

    var sprite: Sprite {
        get { state.withLock { $0.sprite } }
        set { state.withLock { $0.sprite = newValue } }
    }

    /// Bumps on every save, so undo coalescing never straddles one.
    var saveCount: Int { state.withLock { $0.saves } }

    /// True exactly once for a brand-new document.
    func takeSetupRequest() -> Bool {
        state.withLock { s in
            defer { s.awaitingSetup = false }
            return s.awaitingSetup
        }
    }
}
