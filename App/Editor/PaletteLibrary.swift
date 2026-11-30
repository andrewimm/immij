import Foundation
import ImmijCore
import Observation

/// Palettes saved for reuse across documents: one JSON file each in Application Support.
@MainActor
@Observable
final class PaletteLibrary {
    static let shared = PaletteLibrary()

    private(set) var saved: [Palette] = []
    var all: [Palette] { Palette.builtIns + saved }

    private let folder = URL.applicationSupportDirectory.appending(path: "Immij/Palettes", directoryHint: .isDirectory)

    private init() { reload() }

    private func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        saved = files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Palette.self, from: Data(contentsOf: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func url(_ name: String) -> URL {
        let safe = name.map { "/:\\".contains($0) ? "-" : $0 }
        return folder.appending(path: String(safe) + ".json")
    }

    func contains(_ name: String) -> Bool { saved.contains { $0.name == name } }

    func save(_ palette: Palette) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(palette).write(to: url(palette.name), options: .atomic)
        reload()
    }

    func remove(_ palette: Palette) throws {
        try FileManager.default.trashItem(at: url(palette.name), resultingItemURL: nil)
        reload()
    }

    /// Reads a palette from any supported file, including another sprite or an indexed image.
    static func load(from url: URL) throws -> Palette {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.deletingPathExtension().lastPathComponent
        if url.pathExtension.lowercased() == "immij" {
            return try SpriteFile.read(wrapper: FileWrapper(url: url)).palette
        }
        let data = try Data(contentsOf: url)
        if url.pathExtension.lowercased() == "imj" { return try IMJ.decode(data).palette }
        if let png = try? PNG.decodeIndexed(data) { return Palette(name: name, colors: png.colors) }
        if ["png", "gif", "tif", "tiff", "bmp"].contains(url.pathExtension.lowercased()) {
            return try ImageImport.sprite(from: data, name: name).palette
        }
        return try PaletteText.parse(data, fallbackName: name)
    }
}
