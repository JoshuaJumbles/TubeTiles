import Testing
import TubeKit
@testable import MonsterKit

@Suite struct SolidCodeTests {
    private func code(_ string: String, ports: Int = 2) -> SolidCode {
        SolidCode(string, portsPerEdge: ports)!
    }

    @Test func anOddNumberOfCrossingsIsNotATile() {
        #expect(SolidCode("o0-0-0-0-0-1", portsPerEdge: 1) == nil)
        #expect(SolidCode("o0-0-0-0-2-1", portsPerEdge: 2) != nil)
        #expect(SolidCode("o0-0-0-0-0-3", portsPerEdge: 2) != nil)
        // Not a code at all.
        #expect(SolidCode("x0-0-0-0-0-0", portsPerEdge: 2) == nil)
        #expect(SolidCode("o0-0-0-0-0", portsPerEdge: 2) == nil)
        #expect(SolidCode("o0-0-0-0-0-4", portsPerEdge: 2) == nil)
    }

    @Test func crossingsFlipBetweenOutsideAndInside() {
        // A limb through the top edge: outside, inside between the two
        // ports, outside again.
        let limb = code("o3-0-0-0-0-0")
        #expect(limb.pieces(ofEdge: 0) == [false, true, false])
        #expect(limb.corners == [false, false, false, false, false, false])

        // The same crossings on a tile that starts inside make a notch.
        #expect(limb.inverted.pieces(ofEdge: 0) == [true, false, true])
        #expect(limb.inverted.corners.allSatisfy { $0 })

        // One crossing on the top edge and one on the bottom: the right
        // half of the tile is inside.
        let half = code("o2-0-0-1-0-0")
        #expect(half.corners == [false, true, true, true, false, false])
        #expect(half.pieces(ofEdge: 3) == [true, true, false])
    }

    @Test func aCodeSurvivesBeingWrittenAndRead() {
        for tile in SolidCode.distinct(portsPerEdge: 2) {
            #expect(SolidCode(tile.description, portsPerEdge: 2) == tile)
            #expect(SolidCode(portsPerEdge: 2, stretches: tile.stretches) == tile)
        }
    }

    @Test func turningMovesTheSolidRoundTheTile() {
        let half = code("o2-0-0-1-0-0")
        let turned = half.transformed(by: TileTransform(turns: 1))
        #expect(turned.description == "o0-2-0-0-1-0")
        #expect(turned.corners == [false, false, true, true, true, false])

        // Three turns bring the inside half to the left, so corner 0 is in.
        let opposite = half.transformed(by: TileTransform(turns: 3))
        #expect(opposite.description == "i1-0-0-2-0-0")
    }

    @Test func flippingSwapsLeftAndRight() {
        let half = code("o2-0-0-1-0-0")
        let flipped = half.transformed(by: TileTransform(mirrored: true))
        #expect(flipped.description == "i1-0-0-2-0-0")
        #expect(flipped.corners == [true, false, false, false, true, true])
    }

    @Test func placementsCombineLikeTileTransforms() {
        let all = TileTransform.all(sides: 6)
        for tile in SolidCode.distinct(portsPerEdge: 2).prefix(60) {
            for first in all {
                let once = tile.transformed(by: first)
                #expect(once.transformed(by: first.inverse) == tile)
                #expect(once.crossingCount == tile.crossingCount)
                for second in all {
                    #expect(once.transformed(by: second) == tile.transformed(by: first.then(second)))
                }
            }
        }
    }

    @Test func theNumberOfDistinctTilesMatchesTheCount() {
        // Counted separately by Burnside's lemma: the rim is a ring of
        // six times the port count stretches, each inside or outside.
        #expect(SolidCode.distinct(portsPerEdge: 1).count == 13)
        #expect(SolidCode.distinct(portsPerEdge: 1, flipping: false).count == 14)
        #expect(SolidCode.distinct(portsPerEdge: 2).count == 414)
        #expect(SolidCode.distinct(portsPerEdge: 2, flipping: false).count == 700)
    }

    @Test func handedTilesAreTheOnesFlippingAdds() {
        let flipping = SolidCode.distinct(portsPerEdge: 2)
        let handed = flipping.filter(\.isHanded).count
        #expect(flipping.count + handed == 700)
    }

    @Test func tilesFitWhenTheyAgreeAcrossAnEdge() {
        // The bottom edge of a tile whose right half is inside, read
        // clockwise (right to left): inside, inside, outside.
        let half = code("o2-0-0-1-0-0")
        let bottom = half.edge(3)
        #expect(bottom.startsInside && !bottom.endsInside)

        // The tile below shows its top edge left to right, so it must start
        // outside and cross at its first port.
        #expect(bottom.facing == SolidEdge(portsPerEdge: 2, pattern: 2, startsInside: false))
        #expect(bottom.facing.facing == bottom)

        // The same tile fits below itself; its flip does not.
        #expect(half.fits(half.edge(0), onEdge: 3))
        let flipped = half.transformed(by: TileTransform(mirrored: true))
        #expect(!half.fits(flipped.edge(0), onEdge: 3))
        // A tile with the right crossings but inside and outside swapped
        // does not fit either.
        #expect(!half.fits(half.inverted.edge(0), onEdge: 3))
    }

    @Test func everyEdgeOfEveryTileHasSomethingThatFits() {
        for tile in SolidCode.distinct(portsPerEdge: 2).prefix(80) {
            for edge in 0..<6 {
                let wanted = tile.edge(edge).facing
                #expect(wanted.pieces == Array(tile.pieces(ofEdge: edge).reversed()))
            }
        }
    }
}
