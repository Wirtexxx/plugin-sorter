import AppKit
import ImageIO

/// How many pixels a picture needs to look sharp at a size on this screen.
enum PictureSize {
    static func pixels(points: CGFloat, scale: CGFloat) -> Int { Int((points * scale).rounded(.up)) }

    /// For a picture whose longest side is shown at `points` on the main screen.
    static func pixels(points: CGFloat) -> Int { pixels(points: points, scale: NSScreen.main?.backingScaleFactor ?? 2) }
}

/// Pictures for the card view, read once at the size they're shown and kept until the file changes.
/// Reads the disk and decodes there and then, so not for the main thread: drawing them later costs nothing.
final class CardPictures {
    static let shared = CardPictures()

    private final class Entry {
        let modified: Date
        let image: NSImage
        init(modified: Date, image: NSImage) { self.modified = modified; self.image = image }
    }

    private let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.totalCostLimit = 128 * 1024 * 1024
        return cache
    }()

    private func key(_ url: URL, _ maxPixels: Int) -> NSString { "\(url.path)#\(maxPixels)" as NSString }

    /// The picture as last read, without touching the disk: safe while the list scrolls.
    func cached(at url: URL, maxPixels: Int) -> NSImage? { cache.object(forKey: key(url, maxPixels))?.image }

    /// The picture with its longest side at most `maxPixels`, never blown up past the file's own size.
    func image(at url: URL, maxPixels: Int) -> NSImage? {
        let key = key(url, maxPixels)
        guard let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else {
            cache.removeObject(forKey: key)
            return nil
        }
        if let entry = cache.object(forKey: key), entry.modified == modified { return entry.image }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary)
        else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) / 2, height: CGFloat(cgImage.height) / 2))
        cache.setObject(Entry(modified: modified, image: image), forKey: key, cost: cgImage.bytesPerRow * cgImage.height)
        return image
    }
}

/// Reads pictures one at a time, newest request first: while a list scrolls, the card that just came into
/// view matters and the ones that went by don't. Main thread only, apart from the reading.
final class PictureLoader {
    static let shared = PictureLoader { CardPictures.shared.image(at: $0, maxPixels: $1) }

    private struct Request {
        let id: Int
        let url: URL
        let maxPixels: Int
        let done: (NSImage?) -> Void
    }

    private let read: (URL, Int) -> NSImage?
    private let queue = DispatchQueue(label: "plugin-sorter.pictures", qos: .userInitiated)
    private var waiting: [Request] = []
    private var nextID = 0
    private var reading = false

    init(read: @escaping (URL, Int) -> NSImage?) {
        self.read = read
    }

    /// `done` is called on the main thread. Returns what `cancel` takes.
    func load(_ url: URL, maxPixels: Int, done: @escaping (NSImage?) -> Void) -> Int {
        nextID += 1
        waiting.append(Request(id: nextID, url: url, maxPixels: maxPixels, done: done))
        next()
        return nextID
    }

    func cancel(_ id: Int) {
        waiting.removeAll { $0.id == id }
    }

    private func next() {
        guard !reading, let request = waiting.popLast() else { return }
        reading = true
        queue.async {
            let image = self.read(request.url, request.maxPixels)
            DispatchQueue.main.async {
                self.reading = false
                request.done(image)
                self.next()
            }
        }
    }
}
