import Foundation
import Testing
@testable import PluginSorterCore

@Suite("Skipping the rescan when nothing changed")
struct FolderStampTests {
    private let dir: TempDir
    private let past = Date(timeIntervalSince1970: 1_000_000)

    init() throws { dir = try TempDir() }

    private func folder(_ relative: String) throws {
        try FileManager.default.createDirectory(at: dir.path(relative), withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: dir.path(relative).path)
    }

    private func stamp() -> [String: Date] { FolderStamp.take([(url: dir.path("root"), depth: 2)]) }

    @Test func anUnchangedTreeGivesTheSameStamp() throws {
        try folder("root/VST3/Vendor")
        #expect(stamp() == stamp())
    }

    @Test func aPluginAddedInAVendorFolderChangesTheStamp() throws {
        try folder("root/VST3/Vendor")
        let before = stamp()
        try FileManager.default.createDirectory(at: dir.path("root/VST3/Vendor/New.vst3"), withIntermediateDirectories: true)
        #expect(stamp() != before)
    }

    @Test func aPluginTwoFoldersBelowItsFormatChangesTheAppStamp() throws {
        try folder("root/VST/Vendor/Sub")
        let take = { FolderStamp.take([(url: self.dir.path("root"), depth: FolderStamp.pluginDepth)]) }
        let before = take()
        try FileManager.default.createDirectory(at: dir.path("root/VST/Vendor/Sub/X.vst"), withIntermediateDirectories: true)
        #expect(take() != before)
    }

    @Test func aFavouriteInANestedCategoryChangesTheAppStamp() throws {
        try folder("fl/Effects/A/B")
        let take = { FolderStamp.take([(url: self.dir.path("fl"), depth: FolderStamp.flDepth)]) }
        let before = take()
        try Data().write(to: dir.path("fl/Effects/A/B/x.fst"))
        #expect(take() != before)
    }

    @Test func insideABundleIsNotWalked() throws {
        try folder("root/VST3/A.vst3/Contents")
        let keys = FolderStamp.take([(url: dir.path("root"), depth: 5)]).keys
        #expect(keys.contains { $0.hasSuffix("A.vst3") })
        #expect(!keys.contains { $0.contains("A.vst3/Contents") })
    }

    @Test func aMissingFolderIsLeftOut() {
        #expect(FolderStamp.take([(url: dir.path("nothing here"), depth: 2)]).isEmpty)
    }

    @Test func theGateScansTheFirstTime() {
        #expect(RefreshGate().needsScan(["a": past], now: past))
    }

    @Test func theGateSkipsAnUnchangedStamp() {
        var gate = RefreshGate()
        gate.scanned(["a": past], at: past)
        #expect(!gate.needsScan(["a": past], now: past.addingTimeInterval(60)))
    }

    @Test func theGateScansAChangedStamp() {
        var gate = RefreshGate()
        gate.scanned(["a": past], at: past)
        #expect(gate.needsScan(["a": past.addingTimeInterval(1)], now: past.addingTimeInterval(60)))
    }

    @Test func theGateScansAfterTenMinutes() {
        var gate = RefreshGate()
        gate.scanned(["a": past], at: past)
        #expect(gate.needsScan(["a": past], now: past.addingTimeInterval(601)))
    }
}
