import AppKit
import Combine
import UniformTypeIdentifiers

/// State of the one-screen window. The four libraries keep doing the work; this joins their results
/// into rows, filters them and reports what happened.
final class AppModel: ObservableObject {
    let sorter: Sorter
    let manager: ManagerLibrary
    let favorites: FavoritesLibrary
    let pictures: FLLibrary
    let labels: UserLabels
    let vault: LicenseVault

    @Published var query = ""
    @Published var filter: CatalogFilter = .all
    @Published var sort: CatalogSort = .name
    @Published var expanded: String?
    /// The tab of a plugin's details, kept from one plugin to the next.
    @Published var detailsTab: DetailsTab = .files
    @Published var banner: Banner?
    /// Keys of the plugins installed since the last "all seen".
    @Published var newKeys: Set<String> = []
    @Published var showFolderSheet = false
    @Published var showCleanupSheet = false
    /// The plugin whose removal window is open.
    @Published var uninstallTarget: ManagedPlugin?
    /// "Don't ask again" in the FL dialog, until the app quits.
    var skipFLCheck = false
    /// FL's plugin database; a demo folder for README screenshots.
    var flRoot = FLDatabase.root { didSet { findFL() } }
    /// FL's database is on this Mac.
    @Published var flFound = FLDatabase.exists
    /// Whether to show anything about FL: without it those columns and tasks would only say "done".
    var usesFL: Bool { flFound || !favorites.entries.isEmpty }
    /// "Don't ask again" in the dialog about open hosts, until the app quits.
    var skipHostCheck = false

    let known: KnownPlugins
    var bag: Set<AnyCancellable> = []
    var bannerTimer: Timer?
    /// The plugin of the uninstall running now.
    var uninstalling: String?
    let refreshes = Debouncer(delay: 0.3)
    /// Reads the cards' pictures ahead once things have settled, so scrolling finds them ready.
    private let warmings = Debouncer(delay: 1)
    /// Whether the window coming back needs a rescan, from the plugin and FL folders' dates.
    var gate = RefreshGate()
    let stamps = DispatchQueue(label: "plugin-sorter.stamps", qos: .utility)
    /// When the window was last told a library changed, and whether a later telling is waiting.
    private var lastForward = Date.distantPast
    private var forwardWaiting = false
    /// `shotTargets` and `wavesShots`, kept until the plugins or their pictures change: the gear menu asks on every redraw.
    var cachedShotTargets: [ManagedPlugin]?
    var cachedWavesShots: [FLPlugin]?
    /// How many times `shotTargets` was built.
    var shotTargetBuilds = 0
    var dialogs = Dialogs()
    /// `allRows`, kept until a library it's made from changes.
    var cachedRows: [CatalogRow]?
    /// `rows` and the filters' counts, kept until something they depend on changes.
    var cachedVisible: [CatalogRow]?
    var cachedCounts: [CatalogFilter: Int] = [:]
    /// `findings`, kept until the installed plugins change.
    var cachedFindings: [CleanupFinding]?
    /// FL's pictures by favourite file, kept until they change: every card asks on every redraw.
    var cachedPictures: [String: FLPlugin]?
    /// Each card's shape by row, kept until the pictures change: reading a file's header on every redraw is slow.
    var cachedRatios: [String: (card: CGFloat, picture: CGFloat)] = [:]

    init(sorter: Sorter = Sorter(), manager: ManagerLibrary = ManagerLibrary(),
         favorites: FavoritesLibrary = FavoritesLibrary(), pictures: FLLibrary = FLLibrary(),
         known: KnownPlugins = KnownPlugins(), labels: UserLabels = UserLabels(),
         vault: LicenseVault = LicenseVault(store: KeychainStore(service: LicenseVault.service))) {
        self.vault = vault
        self.known = known
        self.labels = labels
        self.sorter = sorter
        self.manager = manager
        self.favorites = favorites
        self.pictures = pictures

        // Any change in a library redraws the window, at most every `forwardInterval`: a background check or scan
        // changes something for every plugin, and the window would be drawn again for each
        for publisher in [sorter.objectWillChange, manager.objectWillChange,
                          favorites.objectWillChange, pictures.objectWillChange, labels.objectWillChange] {
            publisher.sink { [weak self] _ in self?.forwardChange() }.store(in: &bag)
        }
        let forgetTargets: (Any) -> Void = { [weak self] _ in
            self?.cachedShotTargets = nil
            self?.cachedWavesShots = nil
            // A retake rewrites the file, so a new picture gets its new shape
            self?.cachedRatios = [:]
        }
        manager.$plugins.sink(receiveValue: forgetTargets).store(in: &bag)
        favorites.$entries.sink(receiveValue: forgetTargets).store(in: &bag)
        favorites.$favorites.sink(receiveValue: forgetTargets).store(in: &bag)
        favorites.$availability.sink(receiveValue: forgetTargets).store(in: &bag)
        pictures.objectWillChange.sink(receiveValue: forgetTargets).store(in: &bag)
        let warm: (Any) -> Void = { [weak self] _ in self?.warmings.schedule { self?.warmPictures() } }
        manager.$plugins.sink(receiveValue: warm).store(in: &bag)
        favorites.$favorites.sink(receiveValue: warm).store(in: &bag)
        pictures.$plugins.sink(receiveValue: warm).store(in: &bag)
        pictures.$localKeys.sink(receiveValue: warm).store(in: &bag)
        // Right away, not on the next run loop pass: a redraw must never see rows older than the data
        let forget: (Any) -> Void = { [weak self] _ in
            self?.cachedRows = nil
            self?.forgetVisible()
        }
        let forgetList: (Any) -> Void = { [weak self] _ in self?.forgetVisible() }
        manager.$results.sink(receiveValue: forgetList).store(in: &bag)
        manager.$sizes.sink(receiveValue: forgetList).store(in: &bag)
        labels.$all.sink(receiveValue: forgetList).store(in: &bag)
        $query.sink(receiveValue: forgetList).store(in: &bag)
        $filter.sink(receiveValue: forgetList).store(in: &bag)
        $sort.sink(receiveValue: forgetList).store(in: &bag)
        $newKeys.sink(receiveValue: forgetList).store(in: &bag)
        manager.$plugins.sink(receiveValue: forget).store(in: &bag)
        manager.$plugins.sink { [weak self] _ in self?.cachedFindings = nil }.store(in: &bag)
        manager.$plugins.sink { [weak self] plugins in
            guard let self = self else { return }
            self.newKeys = self.known.update(with: plugins)
        }.store(in: &bag)
        favorites.$entries.sink(receiveValue: forget).store(in: &bag)
        favorites.$favorites.sink(receiveValue: forget).store(in: &bag)
        favorites.$availability.sink(receiveValue: forget).store(in: &bag)
        pictures.$plugins.sink { [weak self] _ in self?.cachedPictures = nil }.store(in: &bag)
        // A tag filter whose last plugin lost the tag would be an empty list with no way out
        labels.$all.dropFirst().sink { [weak self] all in
            guard let self = self, case .tag(let tag) = self.filter else { return }
            let used = all.values.contains { $0.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } }
            if !used { self.filter = .all }
        }.store(in: &bag)
        labels.$saveError.compactMap { $0 }.sink { [weak self] error in
            self?.show(Banner(source: .manager(.failed(error)), isError: true, undo: nil))
        }.store(in: &bag)
        observeStatuses()
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &bag)
    }

    /// How often at most a burst of library changes redraws the window.
    static let forwardInterval: TimeInterval = 0.05

    /// Tells the window a library changed: at once after a quiet spell, otherwise once more when the
    /// interval is up, so the last change of a burst is never lost.
    private func forwardChange() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.forwardChange() }
            return
        }
        guard !forwardWaiting else { return }
        let wait = Self.forwardInterval - Date().timeIntervalSince(lastForward)
        if wait <= 0 {
            lastForward = Date()
            objectWillChange.send()
            return
        }
        forwardWaiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self = self else { return }
            self.forwardWaiting = false
            self.lastForward = Date()
            self.objectWillChange.send()
        }
    }
}
