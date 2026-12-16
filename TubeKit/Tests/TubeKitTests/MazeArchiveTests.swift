import Foundation
import Testing
@testable import TubeKit

@MainActor
struct MazeArchiveTests {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("MazeArchiveTests-\(UUID().uuidString)", isDirectory: true)

    private func files() throws -> [String] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    private func removeFolder() { try? FileManager.default.removeItem(at: folder) }

    private func fill(_ names: [String]) async throws -> [SavedMaze] {
        let archive = MazeArchive(folder: folder)
        await archive.load()
        for (index, name) in names.enumerated() {
            // Whole seconds, as that is all the files keep.
            let date = Date(timeIntervalSince1970: 1_800_000_000 + Double(index))
            try archive.save(SavedMaze(name: name, created: date, modified: date, maze: Maze(portsPerEdge: 3, radius: 2)))
        }
        return archive.mazes
    }

    @Test func savedMazesComeBackNewestFirst() async throws {
        defer { removeFolder() }
        let saved = try await fill(["Maze 1", "Maze 2", "Maze 3"])
        let archive = MazeArchive(folder: folder)
        #expect(archive.mazes.isEmpty)
        #expect(!archive.isReady)
        await archive.load()
        #expect(archive.isReady)
        #expect(archive.mazes == saved)
        #expect(archive.mazes.map(\.name) == ["Maze 3", "Maze 2", "Maze 1"])
    }

    @Test func nothingChangesOnDiskBeforeLoading() async throws {
        defer { removeFolder() }
        let saved = try await fill(["Maze 1", "Maze 2"])
        let before = try files()
        let archive = MazeArchive(folder: folder)
        #expect(throws: MazeArchive.Failure.self) {
            try archive.save(SavedMaze(name: "Maze 1", maze: Maze(portsPerEdge: 3, radius: 1)))
        }
        #expect(throws: MazeArchive.Failure.self) { try archive.rename(id: saved[0].id, to: "Other") }
        #expect(throws: MazeArchive.Failure.self) { try archive.delete(id: saved[0].id) }
        #expect(try files() == before)
        await archive.load()
        #expect(archive.mazes == saved)
        #expect(archive.unusedName() == "Maze 3")
    }

    @Test func savingWhileLoadingIsRefusedAndLosesNothing() async throws {
        defer { removeFolder() }
        let saved = try await fill((1...30).map { "Maze \($0)" })
        let archive = MazeArchive(folder: folder)
        let loading = Task { await archive.load() }
        while archive.state == .waiting { await Task.yield() }
        // Nothing suspends between here and the save, so if loading is still
        // going now it is still going then.
        if archive.state == .loading {
            #expect(throws: MazeArchive.Failure.self) {
                try archive.save(SavedMaze(name: "Maze 1", maze: Maze(portsPerEdge: 3, radius: 1)))
            }
        }
        await loading.value
        #expect(archive.mazes == saved)
    }

    @Test func loadingAgainKeepsWhatWasSavedSince() async throws {
        defer { removeFolder() }
        _ = try await fill(["Maze 1"])
        let archive = MazeArchive(folder: folder)
        await archive.load()
        try archive.save(SavedMaze(name: "Maze 2", maze: Maze(portsPerEdge: 3, radius: 1)))
        let mazes = archive.mazes
        await archive.load()
        #expect(archive.mazes == mazes)
    }

    @Test func theWorkingCopyIsReadyBeforeLoadingAndIsNotListed() async throws {
        defer { removeFolder() }
        let saved = try await fill(["Maze 1"])
        let first = MazeArchive(folder: folder)
        first.saveWorkingCopy(WorkingCopy(
            maze: Maze(portsPerEdge: 3, radius: 2), symmetry: .mirror, kept: [], documentID: saved[0].id
        ))
        let archive = MazeArchive(folder: folder)
        #expect(archive.loadWorkingCopy()?.documentID == saved[0].id)
        await archive.load()
        #expect(archive.mazes == saved)
    }

    @Test func anUnreadableFileIsSkippedAndKept() async throws {
        defer { removeFolder() }
        let saved = try await fill(["Maze 1"])
        try Data("not a maze".utf8).write(to: folder.appendingPathComponent("broken.json"))
        let archive = MazeArchive(folder: folder)
        await archive.load()
        #expect(archive.mazes == saved)
        #expect(try files().contains("broken.json"))
    }

    @Test func anArchiveInMemoryIsReadyAtOnce() throws {
        let archive = MazeArchive(folder: nil)
        #expect(archive.isReady)
        try archive.save(SavedMaze(name: "Maze 1", maze: Maze(portsPerEdge: 3, radius: 1)))
        #expect(archive.mazes.count == 1)
    }
}

struct MaskedRegionCacheTests {
    private func key(width: Double) -> MaskedRegionCache.Key {
        .init(
            mask: .rectangle(width: width, height: 5),
            portsPerEdge: 3, gauge: .standard, tiling: .hexagonal, radius: 3
        )
    }

    @Test func aRegionIsWorkedOutOnce() {
        let cache = MaskedRegionCache()
        let first = cache.region(for: key(width: 5))
        #expect(cache.region(for: key(width: 5)) == first)
        #expect(cache.computedCount == 1)
        #expect(cache.region(for: key(width: 7)) != first)
        #expect(cache.computedCount == 2)
    }

    @Test func theOldestRegionIsLetGo() {
        let cache = MaskedRegionCache(limit: 2)
        for width in [5.0, 6, 7] { _ = cache.region(for: key(width: width)) }
        _ = cache.region(for: key(width: 7))
        #expect(cache.computedCount == 3)
        _ = cache.region(for: key(width: 5))
        #expect(cache.computedCount == 4)
    }
}
