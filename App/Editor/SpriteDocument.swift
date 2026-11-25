import ImmijCore
import SwiftUI
import Synchronization
import UniformTypeIdentifiers

extension UTType {
    static let immijSprite = UTType(exportedAs: "dev.immij.sprite", conformingTo: .package)
}

/// SwiftUI may snapshot and write from any thread, so this holds just a locked copy of the
/// sprite. The main-actor `Editor` owns editing and pushes each committed change here.
final class SpriteDocument: ReferenceFileDocument {
    static let readableContentTypes: [UTType] = [.immijSprite]
    static let writableContentTypes: [UTType] = [.immijSprite]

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
        let sprite = try SpriteFile.read(wrapper: configuration.file)
        state = Mutex(State(sprite: sprite, awaitingSetup: false))
    }

    func snapshot(contentType: UTType) throws -> Sprite {
        state.withLock { $0.saves += 1; return $0.sprite }
    }

    func fileWrapper(snapshot: Sprite, configuration: WriteConfiguration) throws -> FileWrapper {
        try SpriteFile.wrapper(for: snapshot, cache: celCache)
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
