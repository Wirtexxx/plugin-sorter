import AppKit
import Foundation
import Testing
@testable import PluginSorterCore

struct PictureShapesTests {
    let dir: TempDir

    init() throws { dir = try TempDir() }

    private func writePicture(_ name: String, width: Int, height: Int, modified: Date) throws -> URL {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let url = dir.path(name)
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        return url
    }

    @Test func aPicturesSizeIsReadFromItsFile() throws {
        let url = try writePicture("a.png", width: 300, height: 100, modified: Date())
        #expect(PictureShapes().pixelSize(at: url) == CGSize(width: 300, height: 100))
    }

    @Test func aRetakenPictureGetsItsNewShape() throws {
        let url = try writePicture("a.png", width: 300, height: 100, modified: Date(timeIntervalSince1970: 1_000_000))
        let shapes = PictureShapes()
        _ = shapes.pixelSize(at: url)
        _ = try writePicture("a.png", width: 100, height: 300, modified: Date(timeIntervalSince1970: 2_000_000))
        #expect(shapes.pixelSize(at: url) == CGSize(width: 100, height: 300))
    }

    @Test func aMissingPictureHasNoSize() {
        #expect(PictureShapes().pixelSize(at: dir.path("gone.png")) == nil)
    }

    @Test func aBrokenPictureHasNoSize() throws {
        let url = dir.path("broken.png")
        try Data("not a picture".utf8).write(to: url)
        #expect(PictureShapes().pixelSize(at: url) == nil)
    }
}
