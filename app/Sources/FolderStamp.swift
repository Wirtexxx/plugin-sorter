import Foundation

/// Modification dates of the folders the scans read, a few levels deep: adding or removing a plugin
/// changes the date of the folder it's in. Cheap: folders only, and never inside a plugin bundle.
enum FolderStamp {
    private static let bundleExtensions: Set<String> = ["vst", "vst3", "component", "clap"]

    /// Each folder's path and date, down to `depth` levels below each place. Missing places are left out.
    static func take(_ places: [(url: URL, depth: Int)]) -> [String: Date] {
        var stamp: [String: Date] = [:]
        for place in places { add(place.url, depth: place.depth, to: &stamp) }
        return stamp
    }

    /// The plugin roots (depth 2: root/VST3/Vendor) and FL's plugin database (depth 3: root/Installed/Effects/VST3).
    static var appPlaces: [(url: URL, depth: Int)] {
        [(PluginInventory.root, 2), (PluginInventory.userRoot, 2), (FLDatabase.root, 3)]
    }

    private static func add(_ url: URL, depth: Int, to stamp: inout [String: Date]) {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey]),
              values.isDirectory == true, let date = values.contentModificationDate else { return }
        stamp[url.path] = date
        guard depth > 0, !bundleExtensions.contains(url.pathExtension.lowercased()) else { return }
        let children = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                                                                     options: [.skipsHiddenFiles])) ?? []
        for child in children { add(child, depth: depth - 1, to: &stamp) }
    }
}

/// Decides whether the window coming back needs a rescan: only when a folder the scans read changed,
/// or the last scan is old enough that something inside a plugin may have.
struct RefreshGate {
    var maxAge: TimeInterval = 600
    private var last: (stamp: [String: Date], at: Date)?

    func needsScan(_ stamp: [String: Date], now: Date) -> Bool {
        guard let last = last else { return true }
        return last.stamp != stamp || now.timeIntervalSince(last.at) > maxAge
    }

    mutating func scanned(_ stamp: [String: Date], at date: Date) {
        last = (stamp, date)
    }
}
