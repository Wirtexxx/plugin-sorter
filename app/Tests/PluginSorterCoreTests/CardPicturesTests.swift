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
        #expect(pictures.image(at: url, maxPixels: 64)?.representations.first?.pixelsWide == 32)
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
        let rep = try #require(image.representations.first)
        #expect(max(rep.pixelsWide, rep.pixelsHigh) == 400)
    }

    @Test func aSmallPictureIsNeverBlownUp() throws {
        let url = try writePicture("small.png", width: 100, height: 50, modified: Date())
        let rep = try #require(CardPictures().image(at: url, maxPixels: 400)?.representations.first)
        #expect(rep.pixelsWide == 100)
    }

    @Test func twoSizesOfOnePictureAreKeptApart() throws {
        let url = try writePicture("big.png", width: 2000, height: 1000, modified: Date())
        let pictures = CardPictures()
        _ = pictures.image(at: url, maxPixels: 300)
        let rep = try #require(pictures.image(at: url, maxPixels: 1200)?.representations.first)
        #expect(rep.pixelsWide == 1200)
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
        let rep = try #require(CardPictures(diskCache: cache).image(at: url, maxPixels: 400)?.representations.first)
        #expect(rep.pixelsWide == 400)
    }

    @Test func aRetakenPictureIsNotTakenFromTheDisk() throws {
        let url = try writePicture("a.png", width: 800, modified: Date(timeIntervalSince1970: 1_000_000))
        let cache = dir.path("thumbs")
        _ = CardPictures(diskCache: cache).image(at: url, maxPixels: 400)
        _ = try writePicture("a.png", width: 300, modified: Date(timeIntervalSince1970: 2_000_000))
        let rep = try #require(CardPictures(diskCache: cache).image(at: url, maxPixels: 400)?.representations.first)
        #expect(rep.pixelsWide == 300)
        // The old copy goes: the folder doesn't grow with every retake
        #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path).count == 1)
    }
}

extension CardPicturesTests {
    /// A wide shot fills the card, so its height must cover the area's: read by its longest side alone,
    /// a 2.6:1 shot came out too low and was blown up.
    @Test func aPictureThatFillsTheCardIsReadTallEnoughToCoverIt() throws {
        let url = try writePicture("wide.png", width: 2600, height: 1000, modified: Date())
        let rep = try #require(CardPictures().image(at: url, maxPixels: 400)?.representations.first)
        let areaHeight = 400 * CardLayout.pictureArea.height / CardLayout.pictureArea.width
        #expect(CGFloat(rep.pixelsHigh) >= areaHeight.rounded(.down))
    }
}
