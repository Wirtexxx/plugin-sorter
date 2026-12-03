import Foundation

/// Every installed plugin, its check results and deletion. Plugins are checked automatically in the
/// background; results are saved, so only new and updated plugins are checked again.
final class ManagerLibrary: ObservableObject {
    @Published var plugins: [ManagedPlugin] = []
    @Published var results: [String: CheckState] = [:]
    @Published var busy = false
    @Published var status: ManagerStatus = .idle
    /// Bytes on disk per bundle (by path), filled in the background after each scan.
    @Published private(set) var sizes: [String: Int64] = [:]
    /// Developer folders with presets and libraries, per vendor. Shown, never deleted.
    @Published private(set) var vendorData: [String: [URL]] = [:]
    /// Sizes of those folders, measured only when a plugin's details are opened: they can hold
    /// hundreds of gigabytes of samples.
    @Published private(set) var folderSizes: [URL: Int64] = [:]
    private var measuring: Set<URL> = []
    private var measuredBundles: [String: MeasuredBundle] = [:]
    /// Bumped by every scan so a slower, older measurement can't overwrite a newer one.
    private var sizeGeneration = 0

    /// Set while the background check runs.
    @Published var isChecking = false
    /// The plugin being checked now, watched only by the line that shows it.
    let live = LiveProgress()

    let queue = DispatchQueue(label: "plugin-sorter.manager", qos: .userInitiated)
    let checkQueue = DispatchQueue(label: "plugin-sorter.checks", qos: .utility)
    let cache: CheckCache
    let demo: Bool
    let runner: Sorter.Runner
    private let inventory: () -> [ManagedPlugin]
    let checker: (PluginBundle) -> [Issue]
    let trasher: (URL) throws -> Void
    let userRoot: URL
    // Owned by the main thread
    var queued: [PluginBundle] = []
    var forgotten: Set<String> = []
    var checkRunning = false
    var batchDone = 0
    var batchTotal = 0
    private var afterScan: [() -> Void] = []
    private let afterScanLock = NSLock()
    private let scans = ScanGate()

    init(demo: Bool = false, cache: CheckCache = CheckCache(),
         runner: @escaping Sorter.Runner = { Shell.runScript($0, admin: $1, env: $2) },
         inventory: @escaping () -> [ManagedPlugin] = PluginInventory.scanAll,
         checker: @escaping (PluginBundle) -> [Issue] = PluginChecker.check,
         trasher: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) },
         userRoot: URL = PluginInventory.userRoot) {
        self.demo = demo
        self.cache = cache
        self.runner = runner
        self.inventory = inventory
        self.checker = checker
        self.trasher = trasher
        self.userRoot = userRoot
    }

    func size(of bundle: PluginBundle) -> Int64? { sizes[bundle.id] }

    func size(of plugin: ManagedPlugin) -> Int64 { plugin.bundles.reduce(0) { $0 + (sizes[$1.id] ?? 0) } }

    /// Measures every bundle and finds developer data folders; runs off the main thread.
    private func computeSizes(for plugins: [ManagedPlugin]) {
        sizeGeneration += 1
        let generation = sizeGeneration
        let known = measuredBundles
        DispatchQueue.global(qos: .utility).async {
            let measured = DiskUsage.sizes(of: plugins.flatMap(\.bundles), known: known)
            let sizes = measured.mapValues(\.size)
            let folders = DiskUsage.dataFolders()
            var vendorData: [String: [URL]] = [:]
            for vendor in Set(plugins.map(\.vendor)) where !vendor.isEmpty {
                let found = DiskUsage.vendorFolders(for: vendor, among: folders)
                if !found.isEmpty { vendorData[vendor] = found }
            }
            DispatchQueue.main.async {
                guard generation == self.sizeGeneration else { return }
                self.measuredBundles = measured
                // Nothing changed is the usual case: no reason to redraw the window
                if sizes != self.sizes { self.sizes = sizes }
                if vendorData != self.vendorData { self.vendorData = vendorData }
            }
        }
    }

    /// Measures developer folders the first time they're shown; later views use the cached size.
    func measure(_ folders: [URL]) {
        let todo = folders.filter { folderSizes[$0] == nil && !measuring.contains($0) }
        guard !todo.isEmpty else { return }
        measuring.formUnion(todo)
        DispatchQueue.global(qos: .utility).async {
            let measured = todo.map { ($0, DiskUsage.size(of: $0)) }
            DispatchQueue.main.async {
                for (url, size) in measured {
                    self.folderSizes[url] = size
                    self.measuring.remove(url)
                }
            }
        }
    }

    func state(of bundle: PluginBundle) -> CheckState { results[bundle.id] ?? .unchecked }

    /// The worst result among the plugin's formats, nil until checked.
    func level(of plugin: ManagedPlugin) -> CheckState.Level? {
        plugin.activeBundles.compactMap { state(of: $0).level }.max()
    }

    func count(_ level: CheckState.Level) -> Int {
        plugins.filter { self.level(of: $0) == level }.count
    }

    /// Repairs available for a checked bundle's problems.
    func fixes(for bundle: PluginBundle) -> [Fix] {
        guard case .done(let issues) = state(of: bundle), !issues.isEmpty else { return [] }
        return PluginFixes.fixes(for: bundle, issues: issues, installed: plugins.flatMap(\.activeBundles))
    }

    /// Runs a repair, then rescans and checks the plugin again so the result shows right away.
    func apply(_ fix: Fix, for plugin: ManagedPlugin?) {
        guard !busy else { return }
        busy = true
        queue.async {
            let result = self.run(fix)
            let moved = result.output.contains("relocated: ")
            var keepError: Error?
            if moved, PluginFixes.isDependency(fix), case .relocate(_, let to) = fix {
                // Another plugin needs it exactly there: never sort it away again
                do { try PluginFixes.keep(to.lastPathComponent) } catch { keepError = error }
            }
            DispatchQueue.main.async {
                self.busy = false
                if let error = keepError {
                    self.status = .failed(error.localizedDescription)
                } else if result.succeeded {
                    self.status = .fixed
                } else {
                    self.status = result.cancelled ? .cancelled : .failed(result.error)
                }
                guard result.succeeded else { return }
                if fix == .resetAUCache {
                    // Saved "not registered" results are out of date now that macOS has looked again
                    self.recheck(self.plugins.map { ManagedPlugin(key: $0.key, name: $0.name, vendor: $0.vendor,
                                                                  bundles: $0.activeBundles.filter { $0.format == .au }) })
                }
                self.scan {
                    if let key = plugin?.key, let updated = self.plugins.first(where: { $0.key == key }) {
                        self.recheck([updated])
                    }
                }
            }
        }
    }

    /// Runs a repair: the script for the shared folders, directly for the user's own.
    private func run(_ fix: Fix) -> Shell.Result {
        let own = userRoot.path + "/"
        do {
            switch fix {
            case .unquarantine(let url) where url.path.hasPrefix(own):
                try UserPlugins.unquarantine(url)
                return Shell.Result(status: 0, output: "", error: "")
            case .relocate(let from, let to) where from.path.hasPrefix(own):
                try UserPlugins.relocate(from: from, to: to)
                return Shell.Result(status: 0, output: "relocated: \(from.lastPathComponent)\n", error: "")
            case .unquarantine(let url):      return runner(["--unquarantine", url.path], true, Shell.ownerEnv)
            case .relocate(let from, let to): return runner(["--relocate", from.path, to.path], true, Shell.ownerEnv)
            case .resetAUCache:               return runner(["--reset-au"], false, Shell.ownerEnv)
            }
        } catch {
            return Shell.Result(status: 1, output: "", error: error.localizedDescription)
        }
    }

    func scan(then completion: (() -> Void)? = nil) {
        guard !demo else { return }
        if let completion = completion {
            afterScanLock.lock()
            afterScan.append(completion)
            afterScanLock.unlock()
        }
        guard scans.request() else { return }
        queue.async {
            self.scans.started()
            // Taken as this scan starts: a completion must see what its caller just changed
            self.afterScanLock.lock()
            let finished = self.afterScan
            self.afterScan = []
            self.afterScanLock.unlock()
            let plugins = self.inventory()
            let saved = self.cache.saved(for: plugins.flatMap(\.bundles))
            DispatchQueue.main.async {
                self.plugins = plugins
                // Saved results first, so the list shows each plugin's state straight away
                var results: [String: CheckState] = [:]
                for bundle in plugins.flatMap(\.bundles) {
                    if self.results[bundle.id] == .running {
                        results[bundle.id] = .running
                    } else if let issues = saved[bundle.id] ?? PluginChecker.knownIssues(bundle) {
                        results[bundle.id] = .done(issues)
                    }
                }
                self.results = results
                // Bundles still here (a cancelled Trash, a reinstall) may be checked again
                self.forgotten.subtract(plugins.flatMap { $0.bundles.map(\.id) })
                self.computeSizes(for: plugins)
                self.checkInBackground(saved: saved)
                finished.forEach { $0() }
            }
        }
    }
}
