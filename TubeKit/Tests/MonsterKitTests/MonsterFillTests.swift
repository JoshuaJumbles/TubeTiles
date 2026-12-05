import Foundation
import Testing
import TubeKit
@testable import MonsterKit

@Suite struct MonsterFillTests {
    private func library(_ codes: [SolidCode], ports: Int = 2) -> MonsterLibrary {
        MonsterLibrary(
            name: "Test", portsPerEdge: ports,
            drawings: codes.map { TileDrawing(code: $0, sheet: "Test") }
        )
    }

    /// The tile at a cell, whether placed or wanted.
    private func tile(at cell: HexCoord, in composition: MonsterComposition) -> SolidCode? {
        composition.placed[cell]?.code ?? composition.gaps[cell]
    }

    /// Checks every pair of neighbours agrees, counting a gap as the tile
    /// it asks for wherever it touches a placed tile.
    private func expectAgreement(in composition: MonsterComposition, closed: Bool) {
        let cells = Set(composition.cells)
        #expect(composition.placed.count + composition.gaps.count == cells.count)
        for cell in cells {
            guard let here = tile(at: cell, in: composition) else {
                Issue.record("Nothing at \(cell)")
                continue
            }
            for edge in 0..<6 {
                let neighbour = cell.neighbour(across: edge)
                if !cells.contains(neighbour) {
                    if closed { #expect(here.pieces(ofEdge: edge).allSatisfy { !$0 }) }
                    continue
                }
                // Two gaps side by side ask nothing of each other.
                if composition.gaps[cell] != nil && composition.gaps[neighbour] != nil { continue }
                guard let there = tile(at: neighbour, in: composition) else { continue }
                #expect(here.fits(there.edge((edge + 3) % 6), onEdge: edge))
            }
        }
    }

    @Test func aFullSetOfTilesLeavesNoGaps() {
        let all = library(SolidCode.distinct(portsPerEdge: 1), ports: 1)
        for seed in 0..<5 as Range<UInt64> {
            let result = MonsterFill.fill(from: all, settings: .init(rings: 3), seed: seed)
            #expect(result.gaps.isEmpty)
            expectAgreement(in: result, closed: true)
        }
    }

    @Test func aSmallSetStillAgreesWhereverTilesTouch() {
        let some = Array(SolidCode.distinct(portsPerEdge: 2).filter { SolidRules().allows($0) }.prefix(30))
        for seed in 0..<5 as Range<UInt64> {
            for closed in [true, false] {
                let settings = MonsterFill.Settings(rings: 3, closesRim: closed, emptiness: 0)
                let result = MonsterFill.fill(from: library(some), settings: settings, seed: seed)
                expectAgreement(in: result, closed: closed)
            }
        }
    }

    @Test func everyPlacementIsTheDrawingTransformed() {
        let some = Array(SolidCode.distinct(portsPerEdge: 2).prefix(60))
        let source = library(some)
        let codes = Dictionary(uniqueKeysWithValues: source.drawings.map { ($0.id, source.code(of: $0)!) })
        let result = MonsterFill.fill(from: source, settings: .init(rings: 3, emptiness: 0.1), seed: 7)
        #expect(result.placed.values.contains { $0.drawing != nil })
        for placement in result.placed.values {
            if let drawing = placement.drawing {
                #expect(codes[drawing]!.transformed(by: placement.transform) == placement.code)
            } else {
                #expect(placement.code.crossingCount == 0 && !placement.code.startsInside)
            }
        }
    }

    @Test func drawingsAreNotFlippedWhenFlipsAreOff() {
        let handed = Array(SolidCode.distinct(portsPerEdge: 2).filter(\.isHanded).prefix(40))
        let settings = MonsterFill.Settings(rings: 3, allowsFlips: false, closesRim: false, emptiness: 0)
        let result = MonsterFill.fill(from: library(handed), settings: settings, seed: 3)
        #expect(result.placed.values.allSatisfy { !$0.transform.mirrored })
    }

    @Test func theSameSeedGivesTheSameFill() {
        let some = library(Array(SolidCode.distinct(portsPerEdge: 2).prefix(50)))
        let first = MonsterFill.fill(from: some, settings: .init(), seed: 42)
        let again = MonsterFill.fill(from: some, settings: .init(), seed: 42)
        let other = MonsterFill.fill(from: some, settings: .init(), seed: 43)
        #expect(first == again)
        #expect(first != other)
    }

    @Test func anEmptyLibraryFillsWithEmptyTiles() {
        let result = MonsterFill.fill(from: library([]), settings: .init(rings: 2), seed: 1)
        #expect(result.gaps.isEmpty)
        #expect(result.placed.count == 19)
        #expect(result.placed.values.allSatisfy { $0.drawing == nil })
    }

    @Test func wantedTilesAreCountedOncePerTile() {
        let limb = SolidCode("o3-0-0-0-0-0", portsPerEdge: 2)!
        var composition = MonsterComposition(portsPerEdge: 2, rings: 1)
        composition.gaps[HexCoord(q: 0, r: 0)] = limb
        composition.gaps[HexCoord(q: 1, r: 0)] = limb.transformed(by: TileTransform(turns: 2))
        let wanted = composition.wanted(flipping: true)
        #expect(wanted.count == 1)
        #expect(wanted.first?.count == 2)
        #expect(wanted.first?.code == limb.canonical)
    }

    @Test func theGridHasTheRightNumberOfCells() {
        #expect(MonsterComposition.cells(rings: 0).count == 1)
        #expect(MonsterComposition.cells(rings: 3).count == 37)
        #expect(MonsterComposition.cells(rings: 3).allSatisfy { $0.ring <= 3 })
    }
}
