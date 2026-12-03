import Testing
import AppKit
import Foundation
@testable import PluginSorterCore

struct CardPicturesTests {
    private let dir: TempDir

    init() throws { dir = try TempDir() }

    /// Writes a PNG of the given pixel width, dated so the test decides whether it "changed".
    private func writePicture(_ name: String, width: Int, height: Int = 4, modified: Date) throws -> URL {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let url = dir.path(name)
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        return url
    }

    @Test func aPictureOnDiskIsRead() throws {
        let url = try writePicture("a.png", width: 8, modified: Date())
        #expect(CardPictures().image(at: url, maxPixels: 64) != nil)
    }

    @Test func aMissingPictureGivesNothing() {
        #expect(CardPictures().image(at: dir.path("gone.png"), maxPixels: 64) == nil)
    }

    @Test func anUnchangedPictureIsNotReadAgain() throws {
        let date = Date(timeIntervalSince1970: 1_000_000)
        let url = try writePicture("a.png", width: 8, modified: date)
        let pictures = CardPictures()
        let first = try #require(pictures.image(at: url, maxPixels: 64))
        #expect(pictures.image(at: url, maxPixels: 64) === first)
    }

    @Test func aRetakenPictureReplacesTheOldOne() throws {
        let url = try writePicture("a.png", width: 8, modified: Date(timeIntervalSince1970: 1_000_000))
        let pictures = CardPictures()
        _ = pictures.image(at: url, maxPixels: 64)
        _ = try writePicture("a.png", width: 32, modified: Date(timeIntervalSince1970: 2_000_000))
        #expect(pixelWidth(of: pictures.image(at: url, maxPixels: 64)) == 32)
    }

    @Test func aRemovedPictureIsForgotten() throws {
        let url = try writePicture("a.png", width: 8, modified: Date())
        let pictures = CardPictures()
        _ = pictures.image(at: url, maxPixels: 64)
        try FileManager.default.removeItem(at: url)
        #expect(pictures.image(at: url, maxPixels: 64) == nil)
    }
}

extension CardPicturesTests {
    @Test func aPictureNotReadYetIsNotInMemory() throws {
        let url = try writePicture("a.png", width: 8, modified: Date())
        #expect(CardPictures().cached(at: url, maxPixels: 64) == nil)
    }

    @Test func aPictureReadOnceIsInMemory() throws {
        let url = try writePicture("a.png", width: 8, modified: Date())
        let pictures = CardPictures()
        let image = try #require(pictures.image(at: url, maxPixels: 64))
        #expect(pictures.cached(at: url, maxPixels: 64) === image)
    }
}

extension CardPicturesTests {
    @Test func aBigPictureIsReadAtTheSizeAsked() throws {
        let url = try writePicture("big.png", width: 2000, height: 1000, modified: Date())
        let image = try #require(CardPictures().image(at: url, maxPixels: 400))
        #expect(try #require(pixelSize(of: image)).longestSide == 400)
    }

    @Test func aSmallPictureIsNeverBlownUp() throws {
        let url = try writePicture("small.png", width: 100, height: 50, modified: Date())
        #expect(pixelWidth(of: CardPictures().image(at: url, maxPixels: 400)) == 100)
    }

    @Test func twoSizesOfOnePictureAreKeptApart() throws {
        let url = try writePicture("big.png", width: 2000, height: 1000, modified: Date())
        let pictures = CardPictures()
        _ = pictures.image(at: url, maxPixels: 300)
        #expect(pixelWidth(of: pictures.image(at: url, maxPixels: 1200)) == 1200)
        #expect(pictures.cached(at: url, maxPixels: 300) != nil)
    }

    @Test func pixelsFollowTheScreen() {
        #expect(PictureSize.pixels(points: 320, scale: 2) == 640)
        #expect(PictureSize.pixels(points: 160, scale: 1.5) == 240)
    }
}

extension CardPicturesTests {
    @Test func aPictureReadOnceComesFromTheDiskNextTime() throws {
        let date = Date(timeIntervalSince1970: 1_000_000)
        let url = try writePicture("big.png", width: 2000, height: 1000, modified: date)
        let cache = dir.path("thumbs")
        _ = CardPictures(diskCache: cache).image(at: url, maxPixels: 400)
        // The original can't be decoded any more, but hasn't changed as far as its date says
        try Data("not a picture".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        #expect(pixelWidth(of: CardPictures(diskCache: cache).image(at: url, maxPixels: 400)) == 400)
    }

    @Test func aRetakenPictureIsNotTakenFromTheDisk() throws {
        let url = try writePicture("a.png", width: 800, modified: Date(timeIntervalSince1970: 1_000_000))
        let cache = dir.path("thumbs")
        _ = CardPictures(diskCache: cache).image(at: url, maxPixels: 400)
        _ = try writePicture("a.png", width: 300, modified: Date(timeIntervalSince1970: 2_000_000))
        #expect(pixelWidth(of: CardPictures(diskCache: cache).image(at: url, maxPixels: 400)) == 300)
        // The old copy goes: the folder doesn't grow with every retake
        #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path).count == 1)
    }
    /// A picture still tied to its PNG is decoded again each time it is drawn, on the main thread, mid-scroll.
    @Test func aPictureIsHeldAsPixelsNotAsItsFile() throws {
        let url = try writePicture("big.png", width: 2000, height: 1000, modified: Date(timeIntervalSince1970: 1_000_000))
        let cache = dir.path("thumbs")
        let fresh = try #require(CardPictures(diskCache: cache).image(at: url, maxPixels: 400))
        let fromDisk = try #require(CardPictures(diskCache: cache).image(at: url, maxPixels: 400))
        for image in [fresh, fromDisk] {
            let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            #expect(cg.utType == nil)
        }
    }
}

/// The picture's real pixels, from its CGImage: `NSImage.representations` reports points on newer macOS.
private func pixelSize(of image: NSImage?) -> (width: Int, height: Int, longestSide: Int)? {
    guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    return (cg.width, cg.height, max(cg.width, cg.height))
}

private func pixelWidth(of image: NSImage?) -> Int? { pixelSize(of: image)?.width }
