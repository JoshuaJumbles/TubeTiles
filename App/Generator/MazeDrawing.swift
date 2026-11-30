import CoreTransferable
import Foundation
import TubeKit
import UniformTypeIdentifiers

/// A maze ready to be shared as an SVG file. The drawing is only produced
/// when something actually asks for it.
struct MazeDrawing: Transferable {
    var maze: Maze
    var options: MazeSVG.Options

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .svg) { drawing in
            Data(MazeSVG.render(drawing.maze, options: drawing.options).utf8)
        }
        .suggestedFileName("TubeTiles maze.svg")
    }

    /// How a maze is drawn for export: plain white tubes, or each path in
    /// its colour from the screen with kept loops left plain. The maze's
    /// name and library go in as the drawing's title and description.
    static func options(
        for maze: Maze, kept: Set<PortRef>, colours: Bool, name: String?, libraryName: String?
    ) -> MazeSVG.Options {
        var options = MazeSVG.Options()
        options.title = name
        options.note = libraryName.map { "Library: \($0)" }
        if colours {
            let paths = maze.paths
            let keptPaths = Set(kept.compactMap { paths.index(of: $0) })
            for (index, path) in paths.paths.enumerated() where !keptPaths.contains(index) {
                options.pathColors[index] = PathTint.hex(for: path)
            }
        }
        return options
    }
}

/// Writes saved mazes into a folder as one SVG file each, named after the
/// maze. A file already there under the same name is replaced.
enum MazeExport {
    struct Outcome: Sendable {
        var written = 0
        /// The names of mazes whose drawings could not be written.
        var failed: [String] = []
        var firstError: String?
    }

    static func write(_ mazes: [SavedMaze], to folder: URL, colours: Bool) -> Outcome {
        // The folder was picked by hand and sits outside the app.
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        // Oldest first, so mazes that share a name are numbered the same
        // way on every export.
        let ordered = mazes.sorted { ($0.created, $0.id.uuidString) < ($1.created, $1.id.uuidString) }
        let names = MazeSVG.fileNames(for: ordered.map(\.name))
        var outcome = Outcome()
        for (saved, fileName) in zip(ordered, names) {
            let options = MazeDrawing.options(
                for: saved.maze, kept: saved.kept, colours: colours, name: saved.name, libraryName: saved.libraryName
            )
            let data = Data(MazeSVG.render(saved.maze, options: options).utf8)
            do {
                try data.write(to: folder.appendingPathComponent(fileName), options: .atomic)
                outcome.written += 1
            } catch {
                outcome.failed.append(saved.name)
                if outcome.firstError == nil { outcome.firstError = error.localizedDescription }
            }
        }
        return outcome
    }
}
