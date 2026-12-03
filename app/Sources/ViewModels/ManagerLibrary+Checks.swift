import Foundation

extension ManagerLibrary {
    // MARK: - Background checks

    /// Queues every bundle that was never checked or changed since.
    func checkInBackground(saved: [String: [Issue]]) {
        guard !demo else { return }
        let waiting = Set(queued.map(\.id))
        // Problems already certain from the files (an AU in a subfolder) need no check
        enqueue(CheckCache.pending(plugins.flatMap(\.activeBundles), saved: saved, forgotten: forgotten)
            .filter { !waiting.contains($0.id) && results[$0.id] != .running && PluginChecker.knownIssues($0) == nil })
    }

    /// Checks these plugins again even if a saved result exists.
    func recheck(_ targets: [ManagedPlugin]) {
        let waiting = Set(queued.map(\.id))
        enqueue(targets.flatMap(\.activeBundles).filter { !waiting.contains($0.id) && results[$0.id] != .running })
    }

    /// Forgets every saved result and checks everything again.
    func recheckAll() {
        cache.clear()
        queued.removeAll()
        results = results.filter { $0.value == .running }
        checkInBackground(saved: [:])
    }

    /// Takes bundles out of the queue, e.g. before they are moved to the Trash.
    func forget(_ bundles: [PluginBundle]) {
        let ids = Set(bundles.map(\.id))
        forgotten.formUnion(ids)
        queued.removeAll { ids.contains($0.id) }
    }

    private func enqueue(_ bundles: [PluginBundle]) {
        guard !bundles.isEmpty else { return }
        if !checkRunning {
            batchDone = 0
            batchTotal = 0
        }
        queued += bundles
        batchTotal += bundles.count
        if !checkRunning { checkNext() }
    }

    private func checkNext() {
        guard !queued.isEmpty else {
            checkRunning = false
            isChecking = false
            live.step = nil
            return
        }
        checkRunning = true
        let bundle = queued.removeFirst()
        results[bundle.id] = .running
        if !isChecking { isChecking = true }
        live.step = CheckProgress(done: batchDone, total: batchTotal,
                                  current: bundle.url.deletingPathExtension().lastPathComponent)
        checkQueue.async {
            let gone = !FileManager.default.fileExists(atPath: bundle.url.path)
            let issues = gone ? nil : self.checker(bundle)
            if let issues = issues { self.cache.store(issues, for: bundle) }
            DispatchQueue.main.async {
                self.batchDone += 1
                if let issues = issues, !self.forgotten.contains(bundle.id) {
                    self.results[bundle.id] = .done(issues)
                } else {
                    self.results[bundle.id] = nil
                }
                self.checkNext()
            }
        }
    }

    /// Turns a plugin off, moving its files to Disabled/ where no host looks, or on again. Nothing is deleted.
    func setDisabled(_ plugin: ManagedPlugin, _ disabled: Bool) {
        let targets = disabled ? plugin.activeBundles : plugin.bundles.filter(\.isDisabled)
        guard !busy, !targets.isEmpty else { return }
        forget(targets)
        busy = true
        let own = targets.filter(\.isUserLevel)
        let shared = targets.filter { !$0.isUserLevel }
        let userRoot = self.userRoot
        queue.async {
            var done = 0
            var failed: [String] = []
            for bundle in own {
                do {
                    try UserPlugins.setDisabled(bundle, disabled, root: userRoot)
                    done += 1
                } catch {
                    failed.append(bundle.displayPath)
                }
            }
            var result: Shell.Result?
            if !shared.isEmpty {
                let run = self.runner([disabled ? "--disable" : "--enable"] + shared.map(\.url.path), true, Shell.ownerEnv)
                done += Self.lines(run, disabled ? "disabled: " : "enabled: ").count
                failed += Self.failures(run)
                result = run
            }
            if own.contains(where: { $0.format == .au }) { _ = self.runner(["--reset-au"], false, Shell.ownerEnv) }
            let status = Self.outcome(done: done, failed: failed, result: result, success: .toggled(disabled: disabled, count: done))
            DispatchQueue.main.async {
                self.busy = false
                self.status = status
                self.scan()
            }
        }
    }

    /// Removes a plugin with what it left behind, all after one administrator password: its files, the
    /// chosen leftovers in the shared folders and the installer receipts that nothing else needs.
    /// Leftovers in the user's own folders go to the Trash afterwards, without the dialog, and only when
    /// the plugin's files are gone: otherwise it would stay installed without its settings.
    func uninstall(_ plugin: ManagedPlugin, leftovers: [Leftover], receipts: [Receipt]) {
        guard !busy else { return }
        forget(plugin.bundles)
        busy = true
        let home = NSHomeDirectory() + "/"
        let ownLeftovers = leftovers.filter { $0.url.path.hasPrefix(home) }
        let sharedLeftovers = leftovers.filter { !$0.url.path.hasPrefix(home) }
        let ownBundles = plugin.bundles.filter(\.isUserLevel)
        let sharedBundles = plugin.bundles.filter { !$0.isUserLevel }
        var args: [String] = []
        if !sharedBundles.isEmpty { args += ["--trash"] + sharedBundles.map(\.url.path) }
        if !sharedLeftovers.isEmpty { args += ["--trash-data"] + sharedLeftovers.map(\.url.path) }
        if !receipts.isEmpty { args += ["--forget-receipt"] + receipts.map(\.id) }
        queue.async {
            var done = 0
            var failed: [String] = []
            for bundle in ownBundles { self.trashOwn(bundle.url, &done, &failed) }
            var result: Shell.Result?
            if !args.isEmpty {
                let run = self.runner(args, true, Shell.ownerEnv)
                done += Self.lines(run, "trashed: ").count + Self.lines(run, "trashed-data: ").count
                failed += Self.failures(run)
                Uninstall.dropFromCache(Set(Self.lines(run, "forgot: ")))
                result = run
            }
            if failed.isEmpty, result?.succeeded ?? true {
                for item in ownLeftovers { self.trashOwn(item.url, &done, &failed) }
            }
            let status = Self.outcome(done: done, failed: failed, result: result, success: .trashed(done))
            DispatchQueue.main.async {
                self.busy = false
                self.status = status
                self.scan()
            }
        }
    }

    /// Moves the bundles to the Trash, through the administrator dialog when they need it.
    func trash(_ bundles: [PluginBundle]) {
        guard !busy, !bundles.isEmpty else { return }
        forget(bundles)
        busy = true
        let own = bundles.filter(\.isUserLevel)
        let shared = bundles.filter { !$0.isUserLevel }
        queue.async {
            var done = 0
            var failed: [String] = []
            for bundle in own { self.trashOwn(bundle.url, &done, &failed) }
            var result: Shell.Result?
            if !shared.isEmpty {
                let run = self.runner(["--trash"] + shared.map(\.url.path), true, Shell.ownerEnv)
                done += Self.lines(run, "trashed: ").count
                failed += Self.failures(run)
                result = run
            }
            let status = Self.outcome(done: done, failed: failed, result: result, success: .trashed(done))
            DispatchQueue.main.async {
                self.busy = false
                self.status = status
                self.scan()
            }
        }
    }

    private func trashOwn(_ url: URL, _ done: inout Int, _ failed: inout [String]) {
        do {
            try trasher(url)
            done += 1
        } catch {
            failed.append(url.path)
        }
    }
}
