import Foundation
import MonsterKit
import Observation

/// The libraries of drawn tiles, saved on the device. Each drawing's picture
/// is a PNG in a folder named after its library.
@Observable @MainActor
final class LibraryStore {
    private(set) var libraries: [MonsterLibrary] = []
    var currentID: UUID?

    init() {
        libraries = Self.load()
        currentID = libraries.first?.id
    }

    var current: MonsterLibrary? {
        libraries.first { $0.id == currentID } ?? libraries.first
    }

    func library(_ id: UUID) -> MonsterLibrary? {
        libraries.first { $0.id == id }
    }

    /// Records drawings whose pictures have already been written, making
    /// the library if it is new.
    func add(_ drawings: [TileDrawing], to id: UUID, named name: String, portsPerEdge: Int) {
        if let index = libraries.firstIndex(where: { $0.id == id }) {
            libraries[index].drawings.append(contentsOf: drawings)
        } else {
            libraries.append(MonsterLibrary(id: id, name: name, portsPerEdge: portsPerEdge, drawings: drawings))
        }
        currentID = id
        save()
    }

    func remove(_ drawing: TileDrawing, from id: UUID) {
        guard let index = libraries.firstIndex(where: { $0.id == id }) else { return }
        libraries[index].drawings.removeAll { $0.id == drawing.id }
        try? FileManager.default.removeItem(at: Self.pictureURL(library: id, drawing: drawing.id))
        save()
    }

    func removeLibrary(_ id: UUID) {
        libraries.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Self.folder(for: id))
        if currentID == id { currentID = libraries.first?.id }
        save()
    }

    // MARK: Files

    nonisolated static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MonsterTiles", isDirectory: true)
    }

    nonisolated static func folder(for library: UUID) -> URL {
        root.appendingPathComponent("Drawings", isDirectory: true)
            .appendingPathComponent(library.uuidString, isDirectory: true)
    }

    nonisolated static func pictureURL(library: UUID, drawing: UUID) -> URL {
        folder(for: library).appendingPathComponent(drawing.uuidString + ".png")
    }

    private static var indexURL: URL { root.appendingPathComponent("libraries.json") }

    private static func load() -> [MonsterLibrary] {
        guard let data = try? Data(contentsOf: indexURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([MonsterLibrary].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: Self.root, withIntermediateDirectories: true)
        try? encoder.encode(libraries).write(to: Self.indexURL, options: .atomic)
    }
}
