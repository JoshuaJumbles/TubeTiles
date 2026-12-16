import Foundation
import Observation

/// A maze saved under a name, with the settings needed to carry on with it.
public struct SavedMaze: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var created: Date
    public var modified: Date
    public var maze: Maze
    public var symmetry: Symmetry
    /// Pipe ends on loops that merging should leave alone.
    public var kept: Set<PortRef>
    /// The name of the library in use when the maze was first saved. Only
    /// a note of the name: the library may since have been renamed or
    /// deleted. Nil for mazes saved before this was recorded.
    public var libraryName: String?

    public init(
        id: UUID = UUID(), name: String, created: Date = Date(), modified: Date = Date(), maze: Maze,
        symmetry: Symmetry = .none, kept: Set<PortRef> = [], libraryName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.created = created
        self.modified = modified
        self.maze = maze
        self.symmetry = symmetry
        self.kept = kept
        self.libraryName = libraryName
    }
}

/// Whatever was on the generator when the app was last used, so it comes
/// back as it was.
public struct WorkingCopy: Codable, Sendable {
    public var maze: Maze
    public var symmetry: Symmetry
    public var kept: Set<PortRef>
    /// The saved maze this was opened from or saved to, if any.
    public var documentID: UUID?

    public init(maze: Maze, symmetry: Symmetry, kept: Set<PortRef>, documentID: UUID?) {
        self.maze = maze
        self.symmetry = symmetry
        self.kept = kept
        self.documentID = documentID
    }
}

/// The saved mazes, kept as one JSON file each in a folder.
///
/// Reading them all takes time, so a new archive starts out empty and
/// `load()` fills it in the background. Until that is done, nothing can be
/// saved, renamed or deleted: a maze that has not appeared yet could
/// otherwise be saved a second time, or its name given to another.
@MainActor
@Observable
public final class MazeArchive {
    public enum Failure: LocalizedError {
        case stillLoading

        public var errorDescription: String? { "The saved mazes are still loading." }
    }

    public enum State: Sendable {
        case waiting, loading, ready
    }

    /// Most recently changed first. Empty until `state` is ready.
    public private(set) var mazes: [SavedMaze] = []
    public private(set) var state: State
    /// Nil keeps everything in memory, for previews and sample data.
    private let folder: URL?

    public init(folder: URL?) {
        self.folder = folder
        state = folder == nil ? .ready : .waiting
    }

    public var isReady: Bool { state == .ready }

    /// Reads every saved maze, away from the main thread. Files that cannot
    /// be read are skipped. Does nothing if loading has already begun.
    public func load() async {
        guard let folder, state == .waiting else { return }
        state = .loading
        let loaded = await Task.detached(priority: .userInitiated) { Self.read(from: folder) }.value
        mazes = loaded
        state = .ready
    }

    private nonisolated static func read(from folder: URL) -> [SavedMaze] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = makeDecoder()
        return files
            .filter { $0.pathExtension == "json" && $0.lastPathComponent != workingCopyName }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(SavedMaze.self, from: data)
            }
            .sorted { $0.modified > $1.modified }
    }

    private nonisolated static let workingCopyName = "working-copy.json"

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private nonisolated static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func write(_ value: some Encodable, to name: String) throws {
        guard let folder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Self.encoder.encode(value).write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    public func maze(id: UUID?) -> SavedMaze? {
        mazes.first { $0.id == id }
    }

    /// A name not yet in use: "Maze 1", "Maze 2", and so on.
    public func unusedName() -> String {
        let taken = Set(mazes.map(\.name))
        var number = mazes.count + 1
        while taken.contains("Maze \(number)") { number += 1 }
        return "Maze \(number)"
    }

    /// Adds the maze, or replaces the saved maze with the same identity.
    public func save(_ maze: SavedMaze) throws {
        guard isReady else { throw Failure.stillLoading }
        try write(maze, to: "\(maze.id.uuidString).json")
        mazes.removeAll { $0.id == maze.id }
        mazes.insert(maze, at: 0)
    }

    public func rename(id: UUID, to name: String) throws {
        guard isReady else { throw Failure.stillLoading }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var maze = maze(id: id), !trimmed.isEmpty else { return }
        maze.name = trimmed
        try write(maze, to: "\(maze.id.uuidString).json")
        if let index = mazes.firstIndex(where: { $0.id == id }) {
            mazes[index] = maze
        }
    }

    public func delete(id: UUID) throws {
        guard isReady else { throw Failure.stillLoading }
        if let folder {
            let url = folder.appendingPathComponent("\(id.uuidString).json")
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        }
        mazes.removeAll { $0.id == id }
    }

    public func loadWorkingCopy() -> WorkingCopy? {
        guard let folder,
              let data = try? Data(contentsOf: folder.appendingPathComponent(Self.workingCopyName))
        else { return nil }
        return try? Self.makeDecoder().decode(WorkingCopy.self, from: data)
    }

    public func saveWorkingCopy(_ copy: WorkingCopy) {
        try? write(copy, to: Self.workingCopyName)
    }
}
