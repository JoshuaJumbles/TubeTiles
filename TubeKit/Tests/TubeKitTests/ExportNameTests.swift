import Testing
@testable import TubeKit

@Suite struct ExportNameTests {
    @Test func aNameGivesTheSameFileEveryTime() {
        #expect(MazeSVG.fileNames(for: ["Maze 12"]) == ["Maze 12.svg"])
        #expect(MazeSVG.fileNames(for: ["Maze 12", "Spiral"]) == ["Maze 12.svg", "Spiral.svg"])
    }

    @Test func charactersAFileNameCannotHoldAreReplaced() {
        #expect(MazeSVG.fileNames(for: ["A/B:C"]) == ["A-B-C.svg"])
        #expect(MazeSVG.fileNames(for: ["  .hidden "]) == ["hidden.svg"])
        #expect(MazeSVG.fileNames(for: [" / ", ""]) == ["-.svg", "Maze.svg"])
    }

    @Test func mazesSharingANameAreNumbered() {
        #expect(MazeSVG.fileNames(for: ["Maze", "Maze", "maze"]) == ["Maze.svg", "Maze 2.svg", "maze 3.svg"])
        // A number already in use by another maze is passed over.
        #expect(MazeSVG.fileNames(for: ["Maze", "Maze 2", "Maze"]) == ["Maze.svg", "Maze 2.svg", "Maze 3.svg"])
        let names = MazeSVG.fileNames(for: ["A", "a", "A 2", "A", "B/", "B:"])
        #expect(Set(names.map { $0.lowercased() }).count == names.count)
    }

    @Test func theNameIsWrittenIntoTheDrawing() {
        var options = MazeSVG.Options()
        #expect(!MazeSVG.render(Maze(portsPerEdge: 4, radius: 1), options: options).contains("<title>"))
        options.title = "Fish & <chips>"
        options.note = "Library: Curves"
        let svg = MazeSVG.render(Maze(portsPerEdge: 4, radius: 1), options: options)
        #expect(svg.contains("<title>Fish &amp; &lt;chips&gt;</title>"))
        #expect(svg.contains("<desc>Library: Curves</desc>"))
    }
}
