import Foundation
import Testing
import TubeKit
@testable import MonsterKit

@Suite struct MonsterLibraryTests {
    @Test func drawingsOfOneTileAreGroupedWhateverTheirTurn() {
        // A tile whose flip no turn gives.
        let half = SolidCode.distinct(portsPerEdge: 2).first(where: \.isHanded)!
        let turned = half.transformed(by: TileTransform(turns: 2))
        let flipped = half.transformed(by: TileTransform(mirrored: true))
        let blank = SolidCode("o0-0-0-0-0-0", portsPerEdge: 2)!
        let early = Date(timeIntervalSince1970: 10)
        let late = Date(timeIntervalSince1970: 20)
        let library = MonsterLibrary(name: "Test", portsPerEdge: 2, drawings: [
            TileDrawing(code: turned, sheet: "B", added: late),
            TileDrawing(code: half, sheet: "A", added: early),
            TileDrawing(code: flipped, sheet: "A", added: early),
            TileDrawing(code: blank, sheet: "A", added: early),
        ])
        let groups = library.groups
        #expect(groups.count == 3)
        #expect(groups[0].code == blank)
        let pair = groups.first { $0.drawings.count == 2 }
        #expect(pair?.code == half.turned)
        #expect(pair?.drawings.map(\.sheet) == ["A", "B"])
        // Each drawing keeps the code it was drawn for.
        #expect(library.code(of: library.drawings[0]) == turned)
    }

    @Test func theCutPieceHoldsTheTileAndItsRunOver() {
        let layout = SheetLayout(tileWidth: 1000)
        let box = layout.tileBox(5)
        #expect(box.side == 1080)
        #expect(box.x == 1800 - 540 && box.y == 1800 - 540)
        // It stays inside its own cell.
        #expect(box.x >= 1200 && box.x + box.side <= 2400)
    }

    @Test func filesAreMatchedToPagesByTheNumberInTheirName() {
        let names = ["Sheet 1 pg2.png", "Sheet 1 pg1.png", "Sheet 1 pg3.png"]
        #expect(SheetTemplate.pages(forFiles: names, pageCount: 3) == [1, 0, 2])
        // The sheet's own number is not the page.
        #expect(SheetTemplate.pages(forFiles: ["Sheet 2 pg1.png"], pageCount: 4) == [0])
        // One page drawn out of several.
        #expect(SheetTemplate.pages(forFiles: ["Drawn pg4.png"], pageCount: 8) == [3])
    }

    @Test func filesWithoutUsefulNumbersAreTakenInNameOrder() {
        #expect(SheetTemplate.pages(forFiles: ["b.png", "a.png"], pageCount: 2) == [1, 0])
        // Two files claiming one page, and a number past the last page.
        #expect(SheetTemplate.pages(forFiles: ["x 1.png", "y 1.png"], pageCount: 2) == [0, 1])
        #expect(SheetTemplate.pages(forFiles: ["Untitled 12.png"], pageCount: 2) == [0])
        // More files than pages: the extra ones are left out.
        #expect(SheetTemplate.pages(forFiles: ["a.png", "b.png", "c.png"], pageCount: 2) == [0, 1, nil])
    }
}
