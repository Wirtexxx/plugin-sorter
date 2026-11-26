import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// How many pixels a picture needs to look sharp at a size on this screen.
enum PictureSize {
    static func pixels(points: CGFloat, scale: CGFloat) -> Int { Int((points * scale).rounded(.up)) }

    /// The widest a card in the grid gets: its column is at least 120 points, so never twice that.
    static let card: CGFloat = 240

    /// For a picture whose longest side is shown at `points` on the main screen.
    static func pixels(points: CGFloat) -> Int { pixels(points: points, scale: NSScreen.main?.backingScaleFactor ?? 2) }
}

/// Pictures for the card view, read once at the size they're shown and kept until the file changes.
/// Reads the disk and decodes there and then, so not for the main thread: drawing them later costs nothing.
final class CardPictures {
    static let shared: CardPictures = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Plugin Sorter", isDirectory: true)
        // Copies cut by the longest side alone, too low for wide shots: their names can't tell them apart
        try? FileManager.default.removeItem(at: caches.appendingPathComponent("Thumbnails", isDirectory: true))
        return CardPictures(diskCache: caches.appendingPathComponent("Thumbnails 2", isDirectory: true))
    }()

    /// Where pictures read once are kept at the size they were asked for: decoding a big PNG takes tens of
    /// milliseconds, reading the small copy a few. Nil keeps them in memory only.
    private let diskCache: URL?

    init(diskCache: URL? = nil) {
        self.diskCache = diskCache
    }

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
        let copy = diskCopy(of: url, maxPixels: maxPixels, modified: modified)
        var cgImage = copy.flatMap(readCopy)
        if cgImage == nil {
            // No copy yet, or a broken one: decode the picture itself and write the copy (again)
            cgImage = decode(url, maxPixels: maxPixels)
            if let copy = copy, let decoded = cgImage { save(decoded, to: copy) }
        }
        guard let cgImage = cgImage else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) / 2, height: CGFloat(cgImage.height) / 2))
        cache.setObject(Entry(modified: modified, image: image), forKey: key, cost: cgImage.bytesPerRow * cgImage.height)
        return image
    }

    private func decode(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.longestSide(source, areaWidth: maxPixels),
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    /// A picture that fills the card (`CardLayout.fill`) is cropped at the sides, so its height has to cover
    /// the area's as well: by the longest side alone a 2.6:1 shot came out too low and was blown up.
    /// Anything else sits whole inside the area, and `areaWidth` as its longest side is enough.
    private static func longestSide(_ source: CGImageSource, areaWidth: Int) -> Int {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = (properties[kCGImagePropertyPixelWidth] as? NSNumber).map({ CGFloat($0.doubleValue) }),
              let h = (properties[kCGImagePropertyPixelHeight] as? NSNumber).map({ CGFloat($0.doubleValue) }),
              CardLayout.mode(for: CGSize(width: w, height: h)) == .fill else { return areaWidth }
        let area = CardLayout.pictureArea
        let coverHeight = CGFloat(areaWidth) * area.height / area.width
        return max(areaWidth, Int((coverHeight * w / h).rounded(.up)))
    }

    /// The small copy's file: named after the picture's path, the size and the picture's date, so a retaken
    /// picture never finds the old copy.
    private func diskCopy(of url: URL, maxPixels: Int, modified: Date) -> URL? {
        guard let diskCache = diskCache else { return nil }
        return diskCache.appendingPathComponent("\(copyPrefix(url, maxPixels))\(Int((modified.timeIntervalSince1970 * 1000).rounded())).png")
    }

    private func copyPrefix(_ url: URL, _ maxPixels: Int) -> String {
        let hash = SHA256.hash(data: Data(url.path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(hash)-\(maxPixels)-"
    }

    private func readCopy(_ copy: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(copy as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// Writes the copy and drops older ones of the same picture at the same size.
    private func save(_ image: CGImage, to copy: URL) {
        let folder = copy.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sameSize = copy.lastPathComponent.components(separatedBy: "-").prefix(2).joined(separator: "-") + "-"
        for old in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where old.hasPrefix(sameSize) && old != copy.lastPathComponent {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
        }
        guard let destination = CGImageDestinationCreateWithURL(copy as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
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
    /// Pictures to read ahead, so they're ready before the list gets to them. Only when nothing on screen waits.
    private var warming: [(url: URL, maxPixels: Int)] = []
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

    /// Reads these ahead, behind anything asked for by a card. Replaces the list of an earlier call.
    func warm(_ urls: [URL], maxPixels: Int) {
        warming = urls.map { ($0, maxPixels) }
        next()
    }

    private func next() {
        guard !reading else { return }
        let url: URL, maxPixels: Int, done: (NSImage?) -> Void
        if let request = waiting.popLast() {
            (url, maxPixels, done) = (request.url, request.maxPixels, request.done)
        } else if !warming.isEmpty {
            (url, maxPixels) = warming.removeFirst()
            done = { _ in }
        } else {
            return
        }
        reading = true
        queue.async {
            let image = self.read(url, maxPixels)
            DispatchQueue.main.async {
                self.reading = false
                done(image)
                self.next()
            }
        }
    }
}
