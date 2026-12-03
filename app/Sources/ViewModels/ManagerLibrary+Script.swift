import Foundation

extension ManagerLibrary {
    // MARK: - Reading what the script did

    /// What follows `prefix` on the lines that start with it.
    static func lines(_ result: Shell.Result, _ prefix: String) -> [String] {
        result.output.split(separator: "\n").filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }

    /// What the script says it didn't do.
    static func failures(_ result: Shell.Result) -> [String] {
        lines(result, "failed: ") + lines(result, "skip: ")
    }

    /// The status of a job that may have done part of its work. `result` is nil when no script was needed.
    static func outcome(done: Int, failed: [String], result: Shell.Result?, success: ManagerStatus) -> ManagerStatus {
        if let result = result, result.cancelled, done == 0 { return .cancelled }
        if !failed.isEmpty { return done > 0 ? .partly(done: done, failed: failed) : .failed(failed.joined(separator: "\n")) }
        if let result = result, !result.succeeded { return result.cancelled ? .partly(done: done, failed: []) : .failed(result.error) }
        return success
    }
}

/// Plugins in ~/Library/Audio/Plug-Ins belong to the user, and the root script stays out of them.
enum UserPlugins {
    /// Moves a bundle to `root`/Disabled or back. Nothing is overwritten.
    static func setDisabled(_ bundle: PluginBundle, _ disabled: Bool, root: URL) throws {
        let target: URL
        if disabled {
            let relative = String(bundle.url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
            target = root.appendingPathComponent(PluginInventory.disabledFolder, isDirectory: true).appendingPathComponent(relative)
        } else {
            target = bundle.enabledURL
        }
        try relocate(from: bundle.url, to: target)
    }

    static func relocate(from: URL, to: URL) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: to.path) else { throw CocoaError(.fileWriteFileExists) }
        try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: from, to: to)
    }

    static func unquarantine(_ url: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-dr", "com.apple.quarantine", url.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard getxattr(url.path, "com.apple.quarantine", nil, 0, 0, 0) < 0 else { throw CocoaError(.fileWriteNoPermission) }
    }
}
