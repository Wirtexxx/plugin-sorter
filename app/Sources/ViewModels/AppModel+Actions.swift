import AppKit
import Combine
import UniformTypeIdentifiers

extension AppModel {
    // MARK: - Actions

    /// A refresh when things have calmed down. The window coming to the front is often a side effect of
    /// our own work: the password dialog closing, a helper that took the focus for a screenshot going away.
    /// What runs then reports back with a scan of its own. Coming back with nothing changed on disk
    /// scans nothing; `force` scans anyway, for work of ours that wrote where the stamp doesn't look.
    func scheduleRefresh(force: Bool = false) {
        guard !sorter.running, !manager.busy, !pictures.capturingAll else { return }
        refreshes.schedule { [weak self] in
            if force { self?.refresh() } else { self?.refreshIfChanged() }
        }
    }

    private func refreshIfChanged() {
        stamps.async {
            let stamp = FolderStamp.take(FolderStamp.appPlaces)
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.gate.needsScan(stamp, now: Date()) else { return }
                self.refresh(stamp: stamp)
            }
        }
    }

    /// Every card's picture at the grid's size, read in the background behind what's on screen.
    func warmPictures() {
        PictureLoader.shared.warm(allRows.compactMap { row in
            artwork(of: row).map { art in
                let shape = cardShape(of: row)
                return (art.url, CardShape.gridPixels(card: shape.card, picture: shape.picture))
            }
        })
    }

    /// Rescans everything.
    func refresh() {
        stamps.async {
            let stamp = FolderStamp.take(FolderStamp.appPlaces)
            DispatchQueue.main.async { [weak self] in self?.refresh(stamp: stamp) }
        }
    }

    /// `stamp` was taken before the scans start, so whatever lands while they run changes the next stamp.
    private func refresh(stamp: [String: Date]) {
        guard !Helper.isHelper() else { return }
        gate.scanned(stamp, at: Date())
        findFL()
        manager.scan()
        favorites.scan()
        pictures.scan()
        sorter.refreshLatestLog()
        sorter.preview(keepStatus: true)
    }

    func findFL() {
        let found = FileManager.default.fileExists(atPath: flRoot.path)
        if found != flFound { flFound = found }
    }

    /// Goes back to every plugin, from a search or filter that found nothing.
    func clearFilters() {
        query = ""
        filter = .all
    }

    /// Runs a change to plugin files now, or asks first while a host that may have them loaded is open.
    func whenHostsClosed(_ action: @escaping () -> Void) {
        let hosts = dialogs.hostsRunning()
        guard !skipHostCheck, !hosts.isEmpty else { return action() }
        let t = L10n(lang: currentLanguage)
        switch dialogs.ask(t("hosts.title", hosts.joined(separator: ", ")), t("hosts.text")) {
        case .cancel:             return
        case .proceed:            action()
        case .continueAndDontAsk: skipHostCheck = true; action()
        }
    }

    func sortFolders() { whenHostsClosed { self.sorter.apply() } }

    func undoSort() { whenHostsClosed { self.sorter.undo() } }

    /// Runs an FL change now, or asks first while FL Studio is open.
    func whenFLClosed(_ action: @escaping () -> Void) {
        guard !skipFLCheck, dialogs.flRunning() else { return action() }
        let t = L10n(lang: currentLanguage)
        switch dialogs.ask(t("flOpen.title"), t("flOpen.text")) {
        case .cancel:             return
        case .proceed:            action()
        case .continueAndDontAsk: skipFLCheck = true; action()
        }
    }

    var currentLanguage: Lang {
        Lang(rawValue: UserDefaults.standard.string(forKey: "language") ?? Lang.system.rawValue) ?? .en
    }

    // MARK: - Licenses

    /// Shows a failed Keychain call above the list. The user closing the password dialog is not one.
    func report(_ error: Error) {
        if let error = error as? SecretStoreError, error == .cancelled { return }
        show(Banner(source: .manager(.failed(error.localizedDescription)), isError: true, undo: nil))
    }

    /// Puts a secret on the pasteboard and takes it off after a minute, if nothing else was copied since.
    func copySecret(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let count = pasteboard.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.secretLifetime) {
            if pasteboard.changeCount == count { pasteboard.clearContents() }
        }
    }

    static let secretLifetime: TimeInterval = 60

    // MARK: - Tasks

    /// Third-party favourites that are FL's plugin picks; stock ones aren't ours to sort or picture.
    var pictureTargets: [FLPlugin] { pictures.plugins.filter { !$0.isStock } }
    var missingPictures: [FLPlugin] { pictures.missing.filter { !$0.isStock } }
    /// Cards of ours the database may have a real picture for: part of the task until looked up once.
    var replaceableCards: [FLPlugin] { pictures.uncheckedCards }
    /// What the pictures task still has to do: favourites with no picture and cards not yet looked up.
    var picturesLeft: Int { missingPictures.count + replaceableCards.count }
    var categoryTotal: Int { favorites.favorites.filter { !$0.isStock }.count }

    /// Nothing left in any task. False until everything is read: every count is 0 before that.
    /// `sorter.running` is left out because each return to the window runs a preview.
    var tasksAllDone: Bool {
        guard sorter.loaded, sorter.applied || sorter.moves.isEmpty else { return false }
        guard usesFL else { return true }
        return favorites.loaded && pictures.loaded && favorites.unsorted.isEmpty && picturesLeft == 0
            && !favorites.busy && !pictures.busy
    }
}
