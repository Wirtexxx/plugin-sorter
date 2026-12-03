import Testing
import Foundation
@testable import PluginSorterCore

@Suite("Card shape")
struct CardShapeTests {
    @Test func aPictureKeepsItsShape() {
        #expect(CardShape.ratio(pixelSize: CGSize(width: 400, height: 200), hasHeader: false) == 2)
    }

    @Test func extremesAreClamped() {
        #expect(CardShape.ratio(pixelSize: CGSize(width: 1000, height: 100), hasHeader: false) == 5.0)
        #expect(CardShape.ratio(pixelSize: CGSize(width: 100, height: 500), hasHeader: false) == 0.25)
    }

    @Test func tallAndWidePluginWindowsKeepTheirShape() {
        // kHs Trance Gate and Waves SSL EQ, as captured
        #expect(abs(CardShape.ratio(pixelSize: CGSize(width: 294, height: 640), hasHeader: false) - 294.0 / 640.0) < 1e-9)
        #expect(abs(CardShape.ratio(pixelSize: CGSize(width: 2000, height: 556), hasHeader: false) - 2000.0 / 556.0) < 1e-9)
    }

    @Test func flPicturesAndMissingSizesKeepTodaysShape() {
        #expect(CardShape.ratio(pixelSize: CGSize(width: 400, height: 400), hasHeader: true) == CardShape.flRatio)
        #expect(CardShape.ratio(pixelSize: nil, hasHeader: false) == CardShape.flRatio)
        #expect(CardShape.ratio(pixelSize: .zero, hasHeader: false) == CardShape.flRatio)
        #expect(abs(CardShape.flRatio - 104.0 / 47.0) < 0.0001)
    }

    @Test func tallCardsAreReadTaller() {
        #expect(CardShape.maxPixels(card: 0.5, picture: 0.5, points: 240) == PictureSize.pixels(points: 480))
        #expect(CardShape.maxPixels(card: 2, picture: 2, points: 240) == PictureSize.pixels(points: 240))
    }

    @Test func aPictureTallerThanItsCardIsReadToCoverTheWidth() {
        // 0.2 in a 0.25 card: 240 wide, so 1200 tall before the crop
        #expect(CardShape.maxPixels(card: 0.25, picture: 0.2, points: 240) == PictureSize.pixels(points: 1200))
    }

    @Test func aPictureWiderThanItsCardIsReadToCoverTheHeight() {
        // 10 in a 5 card: 48 tall, so 480 wide before the crop
        #expect(CardShape.maxPixels(card: 5, picture: 10, points: 240) == PictureSize.pixels(points: 480))
    }

    @Test func thePictureRatioIsNotClamped() {
        #expect(CardShape.pictureRatio(pixelSize: CGSize(width: 1000, height: 100), hasHeader: false) == 10)
        #expect(CardShape.pictureRatio(pixelSize: CGSize(width: 400, height: 400), hasHeader: true) == CardShape.flRatio)
        #expect(CardShape.pictureRatio(pixelSize: nil, hasHeader: false) == CardShape.flRatio)
    }

    @Test func aNarrowWindowStillHasOneColumn() {
        #expect(Masonry.columnCount(width: 50) == 1)
        #expect(Masonry.columnCount(width: 0) == 1)
        #expect(Masonry.columnCount(width: 248) == 2)
        #expect(Masonry.columnCount(width: 247) == 1)
    }

    @Test func aWindowWideEnoughHoldsSevenColumns() {
        // 7 columns of 120 with 6 gaps of 8
        #expect(Masonry.columnCount(width: 888) == 7)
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

    @Test func shortColumnsStretchTheirLastCardsToEvenTheBottom() {
        // Columns end at 200 and 260: the short one's last two cards share the 60
        let heights: [CGFloat] = [100, 260, 100]
        let columns = [[0, 2], [1]]
        let extra = Masonry.bottomFill(heights: heights, columns: columns, spacing: 0)
        #expect(extra == [30, 0, 30])
    }

    @Test func aCardIsNeverStretchedPastHalfAgainItsHeight() {
        let extra = Masonry.bottomFill(heights: [20, 300], columns: [[0], [1]], spacing: 0)
        #expect(extra == [10, 0])
    }

    @Test func onlyTheLastThreeCardsOfAColumnStretch() {
        let heights: [CGFloat] = [100, 100, 100, 100, 700]
        let extra = Masonry.bottomFill(heights: heights, columns: [[0, 1, 2, 3], [4]], spacing: 0)
        #expect(extra[0] == 0)
        #expect(extra[1] == 50 && extra[2] == 50 && extra[3] == 50)
    }

    @Test func anEmptyColumnLeavesTheOthersAlone() {
        #expect(Masonry.bottomFill(heights: [10, 50], columns: [[0], [1], []], spacing: 8) == [0, 0])
    }
}

