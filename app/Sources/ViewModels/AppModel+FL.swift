import AppKit
import Combine
import UniformTypeIdentifiers

extension AppModel {
    // MARK: - FL for one row

    /// Formats in the order a star picks them, as in the favourites list.
    private static let preference = ["VST3", "CLAP", "AudioUnit", "VST"]

    /// The section FL files the plugin under, "Effects" or "Generators".
    func section(of row: CatalogRow) -> String {
        row.favorites.first?.section ?? row.entries.first?.section ?? "Effects"
    }

    /// The FL category folder of the plugin's favourite, nil at the top of its section.
    func category(of row: CatalogRow) -> String? {
        row.favorites.lazy.compactMap { FLCategories.folder(of: $0, root: self.flRoot) }.first
    }

    /// The picture FL shows for the plugin's favourite.
    func picture(of row: CatalogRow) -> FLPlugin? {
        let index: [String: FLPlugin]
        if let cached = cachedPictures {
            index = cached
        } else {
            index = Dictionary(pictures.plugins.map { ($0.fst.path, $0) }, uniquingKeysWith: { first, _ in first })
            cachedPictures = index
        }
        return row.favorites.lazy.compactMap { index[$0.fst.path] }.first
    }

    func isFavorite(_ entry: InstalledEntry) -> Bool { favorites.isFavorite(entry) }

    /// A click on the star.
    func tapStar(_ row: CatalogRow) {
        switch StarTap(row: row, busy: favorites.busy) {
        case .toggle: toggleFavorite(row)
        case .notSeen: show(Banner(source: .manager(.notSeenByFL), isError: false, undo: nil))
        case .wait: break
        }
    }

    /// The star: removes every favourite of the plugin, or adds its preferred format.
    private func toggleFavorite(_ row: CatalogRow) {
        whenFLClosed {
            if row.isFavorite {
                self.favorites.remove(row.favorites)
            } else if let entry = self.preferred(row) {
                self.favorites.toggle(entry, added: self.adoptShot(of: row))
            }
        }
    }

    /// A format pill in the details: that one format in or out of the favourites.
    func toggle(_ entry: InstalledEntry) {
        let row = allRows.first { $0.entries.contains { $0.id == entry.id } }
        whenFLClosed { self.favorites.toggle(entry, added: row.flatMap(self.adoptShot)) }
    }

    /// Hands the plugin's screenshot to its new favourite, when the app has one.
    private func adoptShot(of row: CatalogRow) -> ((URL) -> Void)? {
        guard let shot = localShot(of: row) else { return nil }
        return { [weak self] fst in self?.pictures.adopt(shot, for: fst) }
    }

    /// What the card shows: FL's picture, or our screenshot, which beats a generated card in FL.
    func artwork(of row: CatalogRow) -> (url: URL, hasHeader: Bool)? {
        PictureChoice.artwork(fl: picture(of: row), shot: localShot(of: row))
    }

    /// The shape of the row's card: its picture's own, read from the file's header.
    func cardRatio(of row: CatalogRow) -> CGFloat { cardShape(of: row).card }

    /// The card's shape and its picture's own, which is cropped to the card when they differ.
    func cardShape(of row: CatalogRow) -> (card: CGFloat, picture: CGFloat) {
        if let shape = cachedRatios[row.id] { return shape }
        let art = artwork(of: row)
        let hasHeader = art?.hasHeader ?? false
        let size = art.flatMap { $0.hasHeader ? nil : PictureShapes.shared.pixelSize(at: $0.url) }
        let shape = (card: CardShape.ratio(pixelSize: size, hasHeader: hasHeader),
                     picture: CardShape.pictureRatio(pixelSize: size, hasHeader: hasHeader))
        cachedRatios[row.id] = shape
        return shape
    }

    /// The app's own picture of the row: a screenshot, or one from the database (Waves ones too, by FL's name).
    private func localShot(of row: CatalogRow) -> URL? {
        row.pictureKeys.first.flatMap { pictures.localPicture(of: $0) }
    }

    /// Rows the database may have a picture for: every one without, not only FL's favourites.
    private var databaseWanted: [String: [String]] {
        PictureTargets.database(allRows) { artwork(of: $0) != nil }
    }

    /// Plugins still without a full-size picture of the app's own, which a capture of everything would open.
    var shotTargets: [ManagedPlugin] {
        if let targets = cachedShotTargets { return targets }
        shotTargetBuilds += 1
        // A picture in FL is no reason to skip one: it's 208×128, too small for a card, unless the user chose it
        let pictured = allRows.filter { PictureChoice.flPictureIsFinal(picture(of: $0)) }.compactMap { $0.plugin?.key }
        let failed = pictures.failedKeys(among: manager.plugins)
        // Our own shots taken at the old small size are taken again; pictures from the database never are
        let blurry = Set(manager.plugins.filter { plugin in
            guard let url = pictures.localPicture(of: plugin.key), pictures.downloadedSHA(of: plugin.key) == nil,
                  let size = PictureShapes.shared.pixelSize(at: url) else { return false }
            return LocalPictures.isLowResolution(size)
        }.map(\.key))
        let targets = LocalPictures.targets(manager.plugins,
                                            skipping: pictures.localKeys.union(pictured).subtracting(blurry).union(failed))
        cachedShotTargets = targets
        return targets
    }

    /// Waves favourites a capture of everything photographs straight into FL, each through its own Audio Unit.
    var wavesShots: [FLPlugin] {
        if let shots = cachedWavesShots { return shots }
        let shots = pictures.plugins.filter(\.needsWavesShot)
        cachedWavesShots = shots
        return shots
    }

    /// Plugins that wouldn't open last time and are left out of a capture until asked for.
    var failedShots: Int { pictures.failedKeys(among: manager.plugins).count }

    /// The shared database first, then a capture of whatever it didn't have.
    func captureAllPictures() {
        var wanted = Dictionary(shotTargets.map { ($0.key, $0.pictureKeys) }, uniquingKeysWith: { a, _ in a })
        for waves in wavesShots { wanted[PictureKey.waves(waves.title)] = [PictureKey.waves(waves.title)] }
        wanted.merge(databaseWanted) { a, _ in a }
        wanted.merge(pictures.downloadedPictures(among: manager.plugins)) { a, _ in a }
        guard !wanted.isEmpty else { return }
        pictures.fetchFromDatabase(wanted) { self.captureRemainingPictures() }
    }

    /// Waves favourites with a picture of ours, by favourite: they go into FL without opening a plugin.
    private func wavesPictures(_ waves: [FLPlugin]) -> [String: URL] {
        var shots: [String: URL] = [:]
        for plugin in waves where FLFavorites.normalize(plugin.info.vendor) == "waves" {
            shots[plugin.id] = pictures.localPicture(of: PictureKey.waves(plugin.title))
        }
        return shots
    }

    /// Asks first: the plugins' windows take over the screen for a while.
    private func captureRemainingPictures() {
        let targets = shotTargets
        let waves = wavesShots
        let wavesLocal = wavesPictures(waves)
        let wavesToOpen = waves.filter { wavesLocal[$0.id] == nil }
        guard !targets.isEmpty || !wavesToOpen.isEmpty else {
            // Everything came from the database: nothing to open, only FL to fill
            if !waves.isEmpty { whenFLClosed { self.pictures.generate(waves, screenshots: false, local: wavesLocal) } }
            return
        }
        let t = L10n(lang: currentLanguage)
        let alert = NSAlert()
        alert.messageText = t("capture.confirm", targets.count + wavesToOpen.count)
        alert.informativeText = t("capture.confirmInfo")
        alert.addButton(withTitle: t("capture.start"))
        alert.addButton(withTitle: t("mgr.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard !waves.isEmpty else { return pictures.captureAll(targets) }
        whenFLClosed {
            self.pictures.captureAll(targets) { self.pictures.generate(waves, screenshots: true, local: wavesLocal) }
        }
    }

    /// Shown only with `defaults write io.github.wirtexxx.plugin-sorter authorTools -bool YES`.
    var showsAuthorTools: Bool { UserDefaults.standard.bool(forKey: "authorTools") }

    /// The author fills the shared picture database: pick the local copy of its repository.
    func exportPicturesForDatabase() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L10n(lang: currentLanguage)("gear.exportPictures")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let plugins = LocalPictures.targets(manager.plugins, skipping: [])
        let waves = pictures.plugins.filter { FLFavorites.normalize($0.info.vendor) == "waves" }
        pictures.exportForDatabase(plugins, waves: waves, into: folder)
    }

    func retryFailedPictures() {
        pictures.forgetFailedShots()
        captureAllPictures()
    }

    /// Removes a plugin for good, and with it the screenshot only it could use.
    func uninstall(_ plugin: ManagedPlugin, leftovers: [Leftover], receipts: [Receipt]) {
        uninstalling = plugin.key
        manager.uninstall(plugin, leftovers: leftovers, receipts: receipts)
    }

    /// The pictures task: the shared database first, then favourites with a picture of ours get it
    /// without opening the plugin, and only the rest are opened.
    func addMissingPictures() {
        let cards = replaceableCards
        let asked = missingPictures + cards
        let ids = Set(asked.map(\.id))
        var wanted: [String: [String]] = [:]
        for row in allRows where row.favorites.contains(where: { ids.contains($0.id) }) {
            if let plugin = row.plugin, !plugin.isWaveShell { wanted[plugin.key] = plugin.pictureKeys }
        }
        for plugin in asked where FLFavorites.normalize(plugin.info.vendor) == "waves" {
            wanted[PictureKey.waves(plugin.title)] = [PictureKey.waves(plugin.title)]
        }
        wanted.merge(databaseWanted) { a, _ in a }
        wanted.merge(pictures.downloadedPictures(among: manager.plugins)) { a, _ in a }
        pictures.fetchFromDatabase(wanted) {
            // Looked up only when the database answered; offline they stay in the task for next time
            if !self.pictures.databaseUnreachable { self.pictures.markChecked(cards) }
            self.addPicturesToFL(cards: cards)
        }
    }

    /// Cards are replaced only by a picture we have; they're never opened for a screenshot here.
    private func addPicturesToFL(cards: [FLPlugin]) {
        let missing = missingPictures
        var shots = wavesPictures(missing + cards)
        for row in allRows {
            guard let shot = row.plugin.flatMap({ pictures.localPicture(of: $0.key) }) else { continue }
            for favorite in row.favorites { shots[favorite.id] = shot }
        }
        let targets = PictureTargets.add(missing: missing, cards: cards, shots: shots)
        whenFLClosed { self.pictures.generate(targets, screenshots: true, local: shots) }
    }

    func setCategory(_ row: CatalogRow, to folder: String?) {
        let favoriteRow = FavoriteRow(key: row.id, name: row.name, vendor: row.vendor,
                                      section: section(of: row), entries: row.entries)
        whenFLClosed { self.favorites.setCategory(favoriteRow, to: folder) }
    }

    private func preferred(_ row: CatalogRow) -> InstalledEntry? {
        let usable = row.entries.filter { favorites.availability[$0.id] != .removed }
        let rank = { (entry: InstalledEntry) in Self.preference.firstIndex(of: entry.format) ?? Self.preference.count }
        // A joined Mono/Stereo row stars its Stereo version, then the best format of it
        return (usable.isEmpty ? row.entries : usable).min {
            (ChannelVariant.rank($0), rank($0)) < (ChannelVariant.rank($1), rank($1))
        }
    }

    func observeStatuses() {
        sorter.$status.dropFirst().sink { [weak self] status in
            guard let self = self else { return }
            switch status {
            case .moved, .undone:
                self.manager.scan()
                self.sorter.preview(keepStatus: true)
                fallthrough
            case .cancelled:
                let undo: (() -> Void)? = { if case .moved = status { return { self.undoSort() } }; return nil }()
                self.show(Banner(source: .sorter(status), isError: false, undo: undo))
            case .partlyMoved(let moved, _):
                self.manager.scan()
                self.sorter.preview(keepStatus: true)
                self.show(Banner(source: .sorter(status), isError: true, undo: moved > 0 ? { self.undoSort() } : nil))
            case .undoIncomplete:
                self.manager.scan()
                self.show(Banner(source: .sorter(status), isError: true, undo: { self.undoSort() }))
            case .failed:
                self.show(Banner(source: .sorter(status), isError: true, undo: nil))
            case .idle, .noFormats, .willMove:
                break
            }
        }.store(in: &bag)

        favorites.$status.dropFirst().sink { [weak self] status in
            guard let self = self, status != .idle else { return }
            var isError = false
            if case .failed = status { isError = true }
            let undo: (() -> Void)? = {
                if case .sorted = status { return { self.whenFLClosed { self.favorites.unsort() } } }
                return nil
            }()
            self.show(Banner(source: .favorites(status), isError: isError, undo: undo))
        }.store(in: &bag)

        pictures.$status.dropFirst().sink { [weak self] status in
            guard let self = self, status != .idle else { return }
            var isError = false
            if case .failed = status { isError = true }
            if status == .databaseUnreachable { isError = true }
            if case .captured(_, let failed) = status {
                isError = !failed.isEmpty   // stays up: it names the plugins
                self.scheduleRefresh(force: true)
            }
            self.show(Banner(source: .pictures(status), isError: isError, undo: nil))
        }.store(in: &bag)

        manager.$status.dropFirst().sink { [weak self] status in
            guard let self = self, status != .idle else { return }
            var isError = false
            switch status {
            case .failed, .partly: isError = true
            case .trashed:
                if let key = self.uninstalling { self.pictures.removeLocalPicture(of: key) }
            default: break
            }
            self.uninstalling = nil
            self.show(Banner(source: .manager(status), isError: isError, undo: nil))
        }.store(in: &bag)
    }

    func show(_ banner: Banner) {
        self.banner = banner
        bannerTimer?.invalidate()
        guard banner.fades else { return }
        bannerTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            if self?.banner?.id == banner.id { self?.banner = nil }
        }
    }
}
