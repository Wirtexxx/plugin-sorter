import Foundation
import ImageIO

/// Pictures' pixel sizes, read from the file's header: no decoding, so a card can have its shape
/// before its picture is read. Remembered until the file changes.
final class PictureShapes {
    static let shared = PictureShapes()

    private struct Entry {
        let modified: Date
        let size: CGSize
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    /// Nil for a missing or broken file; nothing is remembered for those.
    func pixelSize(at url: URL) -> CGSize? {
        guard let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else {
            return nil
        }
        lock.lock()
        let known = entries[url.path]
        lock.unlock()
        if let known = known, known.modified == modified { return known.size }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let h = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else { return nil }
        let size = CGSize(width: w, height: h)
        lock.lock()
        entries[url.path] = Entry(modified: modified, size: size)
        lock.unlock()
        return size
    }
}
