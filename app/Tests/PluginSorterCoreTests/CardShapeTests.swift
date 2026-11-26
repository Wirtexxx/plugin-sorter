import Testing
import Foundation
@testable import PluginSorterCore

@Suite("Card shape")
struct CardShapeTests {
    @Test func aPictureKeepsItsShape() {
        #expect(CardShape.ratio(pixelSize: CGSize(width: 400, height: 200), hasHeader: false) == 2)
    }

    @Test func extremesAreClamped() {
        #expect(CardShape.ratio(pixelSize: CGSize(width: 1000, height: 100), hasHeader: false) == 3.0)
        #expect(CardShape.ratio(pixelSize: CGSize(width: 100, height: 500), hasHeader: false) == 0.5)
        #expect(CardShape.isClamped(CGSize(width: 1000, height: 100)) == true)
        #expect(CardShape.isClamped(CGSize(width: 400, height: 200)) == false)
    }

    @Test func flPicturesAndMissingSizesKeepTodaysShape() {
        #expect(CardShape.ratio(pixelSize: CGSize(width: 400, height: 400), hasHeader: true) == CardShape.flRatio)
        #expect(CardShape.ratio(pixelSize: nil, hasHeader: false) == CardShape.flRatio)
        #expect(CardShape.ratio(pixelSize: .zero, hasHeader: false) == CardShape.flRatio)
        #expect(abs(CardShape.flRatio - 104.0 / 47.0) < 0.0001)
    }

    @Test func tallCardsAreReadTaller() {
        #expect(CardShape.maxPixels(ratio: 0.5) == PictureSize.pixels(points: 480))
        #expect(CardShape.maxPixels(ratio: 2) == PictureSize.pixels(points: 240))
    }

    @Test func aNarrowWindowStillHasOneColumn() {
        #expect(Masonry.columnCount(width: 50) == 1)
        #expect(Masonry.columnCount(width: 0) == 1)
        #expect(Masonry.columnCount(width: 248) == 2)
        #expect(Masonry.columnCount(width: 247) == 1)
    }

    @Test func cardsGoToTheShortestColumn() {
        #expect(Masonry.columns(heights: [100, 50, 50, 50], count: 2, spacing: 0) == [[0, 3], [1, 2]])
    }

    @Test func tiesGoLeftSoOrderReadsAcross() {
        #expect(Masonry.columns(heights: [10, 10, 10], count: 3) == [[0], [1], [2]])
    }

    @Test func moreColumnsThanCards() {
        #expect(Masonry.columns(heights: [10], count: 3) == [[0], [], []])
    }
}
