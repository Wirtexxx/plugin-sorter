import Foundation

/// The shape a gallery card takes: its picture's own proportions, kept inside a sane range.
enum CardShape {
    /// Every real plugin window fits inside, so cards take their picture's shape; past these, an odd picture
    /// fills the card and is cropped rather than making a card a screen tall or a sliver.
    static let minRatio: CGFloat = 0.25
    static let maxRatio: CGFloat = 5.0

    /// The FL picture's shape: 104 wide, and 47 tall below its 17 pt header.
    static let flRatio: CGFloat = FLCard.size.width / (FLCard.size.height - FLCard.header)

    /// The width-to-height ratio a card takes. FL pictures and pictures of unknown size keep the FL shape.
    static func ratio(pixelSize: CGSize?, hasHeader: Bool) -> CGFloat {
        guard !hasHeader, let size = pixelSize, size.width > 0, size.height > 0 else { return flRatio }
        return min(max(size.width / size.height, minRatio), maxRatio)
    }

    /// The picture's own width-to-height ratio, unclamped. FL pictures and unknown sizes have the FL shape.
    static func pictureRatio(pixelSize: CGSize?, hasHeader: Bool) -> CGFloat {
        guard !hasHeader, let size = pixelSize, size.width > 0, size.height > 0 else { return flRatio }
        return size.width / size.height
    }

    /// The longest side, in pixels, a picture of ratio `picture` takes when it fills a card of ratio `card`
    /// `points` wide: a picture taller than its card covers the width, a wider one covers the height.
    static func maxPixels(card: CGFloat, picture: CGFloat, points: CGFloat) -> Int {
        let side = picture <= card ? points * max(1, 1 / picture) : points / card * max(1, picture)
        return PictureSize.pixels(points: side)
    }

    /// What a gallery card reads: enough for the widest column, so a resize doesn't read it again.
    static func gridPixels(card: CGFloat, picture: CGFloat) -> Int {
        maxPixels(card: card, picture: picture, points: Masonry.maxColumn)
    }
}

/// Lays cards out in columns of uneven heights, Pinterest-style.
enum Masonry {
    /// The narrowest a column gets, so a usual window holds six or seven of them.
    static let minColumn: CGFloat = 120
    /// The widest: a column is never twice the narrowest, or two would fit in its place.
    static let maxColumn: CGFloat = 2 * minColumn

    /// How many columns of at least `minimum` points fit in `width`, always at least one.
    static func columnCount(width: CGFloat, minimum: CGFloat = Masonry.minColumn, spacing: CGFloat = 8) -> Int {
        max(1, Int((width + spacing) / (minimum + spacing)))
    }

    /// How much taller each card gets so every column ends level with the longest one. A short column's
    /// last few cards share the difference, none past half again its height: a picture is cropped a little
    /// rather than the bottom of the gallery left ragged.
    static func bottomFill(heights: [CGFloat], columns: [[Int]], spacing: CGFloat = 8,
                           cards: Int = 3, stretch: CGFloat = 0.5) -> [CGFloat] {
        var extra = Array(repeating: CGFloat(0), count: heights.count)
        guard !columns.contains(where: \.isEmpty) else { return extra }
        let ends = columns.map { column in
            column.reduce(CGFloat(0)) { $0 + heights[$1] } + spacing * CGFloat(column.count - 1)
        }
        let bottom = ends.max() ?? 0
        for (column, end) in zip(columns, ends) {
            var left = bottom - end
            var last = Array(column.suffix(cards))
            // Even shares, the rest passed on to the others when a small card hits its limit
            while left > 0.5, !last.isEmpty {
                let share = left / CGFloat(last.count)
                var next: [Int] = []
                for index in last {
                    let room = heights[index] * stretch - extra[index]
                    let given = min(share, room)
                    extra[index] += given
                    left -= given
                    if room > share { next.append(index) }
                }
                last = next
            }
        }
        return extra
    }

    /// Indices of `heights` split into `count` columns (at least one). Each card goes to the column
    /// that is shortest so far, ties to the left, so the order reads across the row.
    static func columns(heights: [CGFloat], count: Int, spacing: CGFloat = 8) -> [[Int]] {
        let n = max(count, 1)
        var columns = Array(repeating: [Int](), count: n)
        var running = Array(repeating: CGFloat(0), count: n)
        for (index, height) in heights.enumerated() {
            var shortest = 0
            for column in 1..<n where running[column] < running[shortest] {
                shortest = column
            }
            columns[shortest].append(index)
            running[shortest] += height + spacing
        }
        return columns
    }
}
