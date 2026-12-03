import Testing
import Foundation
@testable import PluginSorterCore

/// How the sources are laid out: `app/Sources` is grouped by layer, and `build.sh` compiles what it finds there.
@Suite("Source layout")
struct LayoutTests {
    private var app: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @Test func noSwiftFileSitsAtTheRootOfSources() throws {
        let root = try FileManager.default.contentsOfDirectory(at: app.appendingPathComponent("Sources"),
                                                               includingPropertiesForKeys: nil)
        #expect(root.filter { $0.pathExtension == "swift" }.isEmpty)
    }

    @Test func fileNamesAreUniqueAcrossFolders() throws {
        // One swiftc call compiles every file, so two files can't share a name
        let names = try swiftSources().map(\.lastPathComponent)
        let duplicates = Dictionary(grouping: names, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        #expect(duplicates.isEmpty, "\(duplicates)")
    }

    @Test func everyHelperSourceListedInBuildShExists() throws {
        let script = try String(contentsOf: app.appendingPathComponent("build.sh"), encoding: .utf8)
        let start = try #require(script.range(of: "HELPER_SOURCES=("))
        let list = script[start.upperBound...].prefix { $0 != ")" }
        let paths = list.split(whereSeparator: \.isWhitespace).map(String.init)
        #expect(paths.count > 5)
        for path in paths {
            #expect(FileManager.default.fileExists(atPath: app.appendingPathComponent(path).path), "\(path) is listed but missing")
        }
    }

    @Test func noFileIsOverFourHundredLines() throws {
        // L10n is a table of translations: long by nature, and easy to read at any length
        var long: [String] = []
        for file in try swiftSources() where file.lastPathComponent != "L10n.swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).count
            if lines > 400 { long.append("\(file.lastPathComponent): \(lines)") }
        }
        #expect(long.isEmpty, "\(long)")
    }

    @Test func buildScriptNeverLooksForSourcesAtTheRoot() throws {
        // Nothing sits directly in Sources any more: a glob there finds no file, and the screenshot build breaks
        let script = try String(contentsOf: app.appendingPathComponent("build.sh"), encoding: .utf8)
        #expect(!script.contains("Sources/*.swift"))
    }
}
