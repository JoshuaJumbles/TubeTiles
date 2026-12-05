import Foundation
import Testing
import TubeKit
@testable import MonsterKit

@Suite struct SolidRulesTests {
    @Test func limbsAndNotchesAreCountedPerEdge() {
        let limb = SolidCode("o3-0-0-0-0-0", portsPerEdge: 2)!
        #expect(limb.limbCount == 1 && limb.notchCount == 0)
        #expect(limb.inverted.limbCount == 0 && limb.inverted.notchCount == 1)

        // A boundary is neither.
        let half = SolidCode("o2-0-0-1-0-0", portsPerEdge: 2)!
        #expect(half.limbCount == 0 && half.notchCount == 0)

        // Four ports hold two limbs on one edge.
        #expect(SolidEdge(portsPerEdge: 4, pattern: 0b1111, startsInside: false).limbCount == 2)
        #expect(SolidEdge(portsPerEdge: 4, pattern: 0b1111, startsInside: true).notchCount == 2)
        // A limb beside a boundary: the gap between them counts as a notch.
        let beside = SolidEdge(portsPerEdge: 3, pattern: 0b111, startsInside: false)
        #expect(beside.limbCount == 1 && beside.notchCount == 1 && beside.endsInside)
        #expect(SolidEdge(portsPerEdge: 3, pattern: 0b101, startsInside: false).limbCount == 1)
    }

    @Test func turningAndFlippingKeepTheCounts() {
        for tile in SolidCode.distinct(portsPerEdge: 2) {
            let flipped = tile.transformed(by: TileTransform(turns: 2, mirrored: true))
            #expect(flipped.limbCount == tile.limbCount && flipped.notchCount == tile.notchCount)
        }
    }

    @Test func rulesNarrowTheSet() {
        let all = SolidCode.distinct(portsPerEdge: 2)
        func count(_ rules: SolidRules) -> Int { all.filter(rules.allows).count }
        #expect(count(SolidRules(maxLimbs: 6, maxNotches: 6)) == 414)
        let plain = count(SolidRules(maxLimbs: 0, maxNotches: 0))
        let oneLimb = count(SolidRules(maxLimbs: 1, maxNotches: 0))
        #expect(plain > 13 && plain < oneLimb && oneLimb < 414)
        // One port has no room for either, so the rules change nothing.
        #expect(SolidCode.distinct(portsPerEdge: 1).allSatisfy(SolidRules(maxLimbs: 0, maxNotches: 0).allows))
        // Swapping inside and outside swaps limbs and notches.
        #expect(count(SolidRules(maxLimbs: 1, maxNotches: 0)) == count(SolidRules(maxLimbs: 0, maxNotches: 1)))
    }
}

@Suite struct SheetLayoutTests {
    @Test func theTileAndItsBleedFitInsideTheCell() {
        for width in [512, 768, 1024, 2048] {
            let layout = SheetLayout(tileWidth: width)
            let reach = Double(width) / 2 * (1 + SheetLayout.bleed)
            #expect(reach * 2 < Double(layout.cellSize))
            #expect(layout.pageWidth == layout.cellSize * 4 && layout.pageHeight == layout.cellSize * 5)
        }
    }

    @Test func cellsRunAlongRowsFromTheTopLeft() {
        let layout = SheetLayout(tileWidth: 1000, columns: 4, rows: 5)
        #expect(layout.cellSize == 1200)
        #expect(layout.cellOrigin(0) == (0, 0))
        #expect(layout.cellOrigin(3) == (3600, 0))
        #expect(layout.cellOrigin(4) == (0, 1200))
        #expect(layout.cellCenter(5) == Point(x: 1800, y: 1800))
    }

    @Test func tilesAreSplitIntoPages() {
        let layout = SheetLayout()
        #expect(layout.pageCount(for: 0) == 1)
        #expect(layout.pageCount(for: 20) == 1)
        #expect(layout.pageCount(for: 21) == 2)

        let codes = Array(SolidCode.distinct(portsPerEdge: 2).prefix(27))
        let template = SheetTemplate(name: "Starter", portsPerEdge: 2, layout: layout, codes: codes)
        #expect(template.pageCount == 2)
        #expect(template.codes(onPage: 0) == Array(codes.prefix(20)))
        #expect(template.codes(onPage: 1) == Array(codes.suffix(7)))
        #expect(template.codes(onPage: 2).isEmpty)
    }

    @Test func aTemplateSurvivesBeingSaved() throws {
        let codes = Array(SolidCode.distinct(portsPerEdge: 2).prefix(9))
        let template = SheetTemplate(name: "Starter", portsPerEdge: 2, layout: SheetLayout(tileWidth: 768), codes: codes)
        let data = try JSONEncoder().encode(template)
        let loaded = try JSONDecoder().decode(SheetTemplate.self, from: data)
        #expect(loaded == template && loaded.codes == codes)
    }
}
