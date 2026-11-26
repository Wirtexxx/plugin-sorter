import Foundation

/// The shape a gallery card takes: its picture's own proportions, kept inside a sane range.
enum CardShape {
    /// Tall or wide enough to stay readable as a card; past these the picture is shown whole on the halftone.
    static let minRatio: CGFloat = 0.5
    static let maxRatio: CGFloat = 3.0

    /// The FL picture's shape: 104 wide, and 47 tall below its 17 pt header.
    static let flRatio: CGFloat = FLCard.size.width / (FLCard.size.height - FLCard.header)

    /// The width-to-height ratio a card takes. FL pictures and pictures of unknown size keep the FL shape.
    static func ratio(pixelSize: CGSize?, hasHeader: Bool) -> CGFloat {
        guard !hasHeader, let size = pixelSize, size.width > 0, size.height > 0 else { return flRatio }
        return min(max(size.width / size.height, minRatio), maxRatio)
    }

    /// True when the picture's own shape is outside the clamp, so it's shown whole rather than cropped.
    static func isClamped(_ size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        let ratio = size.width / size.height
        return ratio < minRatio || ratio > maxRatio
    }

    /// The longest side, in pixels, a picture is shown at in a 240 pt column at this ratio.
    static func maxPixels(ratio: CGFloat) -> Int {
        PictureSize.pixels(points: PictureSize.card * max(1, 1 / ratio))
    }
}

/// Lays cards out in columns of uneven heights, Pinterest-style.
enum Masonry {
    /// How many columns of at least `minimum` points fit in `width`, always at least one.
    static func columnCount(width: CGFloat, minimum: CGFloat = 120, spacing: CGFloat = 8) -> Int {
        max(1, Int((width + spacing) / (minimum + spacing)))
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
