import AppKit
import Combine
import UniformTypeIdentifiers

extension AppModel {
    // MARK: - Rows

    /// Asked for several times per redraw (the list and each filter's count), so built once.
    var allRows: [CatalogRow] {
        if let rows = cachedRows { return rows }
        let removed = Set(favorites.availability.filter { $0.value == .removed }.map(\.key))
        let rows = PluginCatalog.rows(plugins: manager.plugins, entries: favorites.entries,
                                      favorites: favorites.favorites, removed: removed)
        cachedRows = rows
        return rows
    }

    /// Old versions and duplicates among the installed plugins; asked for on every redraw, so built once.
    var findings: [CleanupFinding] {
        if let findings = cachedFindings { return findings }
        let findings = Cleanup.findings(manager.plugins)
        cachedFindings = findings
        return findings
    }

    /// Space the finding's files take.
    func size(of finding: CleanupFinding) -> Int64 { finding.bundles.reduce(0) { $0 + (manager.sizes[$1.path] ?? 0) } }

    func forgetVisible() {
        cachedVisible = nil
        cachedCounts = [:]
    }

    /// The list as it is on screen. Asked for several times per redraw.
    var rows: [CatalogRow] {
        if let rows = cachedVisible { return rows }
        let rows = visibleRows()
        cachedVisible = rows
        return rows
    }

    private func visibleRows() -> [CatalogRow] {
        let matching = allRows.filter { row in
            passes(row, filter)
                && (query.isEmpty || row.name.localizedCaseInsensitiveContains(query)
                    || row.vendor.localizedCaseInsensitiveContains(query)
                    || tags(of: row).contains { $0.localizedCaseInsensitiveContains(query) })
        }
        guard sort == .size else { return matching }
        return matching.sorted { size(of: $0) > size(of: $1) }
    }

    /// The list as it is on screen now, with the search and the filter applied.
    func exportRows() -> [ExportRow] {
        rows.map { ExportRow(row: $0, level: level(of: $0), sizeBytes: size(of: $0), tags: tags(of: $0)) }
    }

    /// Asks where to save the visible list and writes it there.
    func export(as format: ExportFormat) {
        let rows = exportRows()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Plugins." + format.rawValue
        if let type = UTType(filenameExtension: format.rawValue) { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try CatalogExport.render(rows, as: format).write(to: url, atomically: true, encoding: .utf8)
            show(Banner(source: .manager(.exported(rows.count)), isError: false, undo: nil))
        } catch {
            show(Banner(source: .manager(.failed(error.localizedDescription)), isError: true, undo: nil))
        }
    }

    /// The user's tags of the row's plugin.
    func tags(of row: CatalogRow) -> [String] { row.plugin.map { labels.labels(of: $0.key).tags } ?? [] }

    func labelColor(of row: CatalogRow) -> LabelColor? { row.plugin.flatMap { labels.labels(of: $0.key).color } }

    func isNew(_ row: CatalogRow) -> Bool { row.plugin.map { newKeys.contains($0.key) } ?? false }

    /// "All seen": the marks go and the list leaves the filter that has nothing left to show.
    func markAllSeen() {
        known.markAllSeen()
        newKeys = []
        if filter == .new { filter = .all }
    }

    func count(_ filter: CatalogFilter) -> Int {
        if let count = cachedCounts[filter] { return count }
        let count = allRows.filter { passes($0, filter) }.count
        cachedCounts[filter] = count
        return count
    }

    func state(of row: CatalogRow) -> RowState {
        let bundles = row.plugin?.bundles ?? []
        let art = artwork(of: row)
        return RowState(id: row.id, name: row.name, vendor: row.vendor, lang: currentLanguage, isStale: row.isStale,
                        isDisabled: row.plugin?.isDisabled ?? false, level: level(of: row),
                        running: bundles.contains { manager.state(of: $0) == .running }, isNew: isNew(row),
                        pills: bundles.map { RowState.Pill(text: $0.format.rawValue, level: manager.state(of: $0).level) },
                        isFavorite: row.isFavorite, isKnownToFL: row.isKnownToFL, category: category(of: row),
                        size: size(of: row), color: labelColor(of: row), isExpanded: expanded == row.id, usesFL: usesFL,
                        favoritesBusy: favorites.busy, pictureURL: art?.url, pictureHasHeader: art?.hasHeader ?? false,
                        picturesBusy: pictures.busy, entries: row.entries.map(\.id), favorites: row.favorites.map(\.id))
    }

    func level(of row: CatalogRow) -> CheckState.Level? {
        if row.isStale { return .failed }
        return row.plugin.flatMap(manager.level)
    }

    func size(of row: CatalogRow) -> Int64 { row.plugin.map(manager.size) ?? 0 }

    private func passes(_ row: CatalogRow, _ filter: CatalogFilter) -> Bool {
        switch filter {
        case .all:               return true
        case .problems:          return (level(of: row) ?? .ok) > .ok
        case .notInFL:           return !row.isFavorite && !row.isStale
        case .disabled:          return row.plugin?.isDisabled ?? false
        case .duplicates:        return row.plugin.map { plugin in findings.contains { $0.pluginKey == plugin.key } } ?? false
        case .new:               return isNew(row)
        case .tag(let tag):      return tags(of: row).contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
        }
    }
}
