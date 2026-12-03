import SwiftUI
import AppKit

extension MainView {
    // MARK: - Header

    var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AppLogo()
                    .padding(.trailing, 4)
                    .help(t("subtitle"))
                searchField
                viewToggle
                gearMenu
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            // On a line of their own: beside the search they squeezed it down to nothing
            filters
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)
            if model.manager.isChecking {
                ProgressLine(live: model.manager.live,
                             label: { t("main.checking", $0.done + 1, $0.total, $0.current) }) { EmptyView() }
            }
            if model.pictures.capturing {
                let downloading = model.pictures.downloading
                ProgressLine(live: model.pictures.live, label: { step in
                    downloading ? t("main.downloading", step.done + 1, step.total)
                        : t("main.capturing", step.done + 1, step.total, step.current)
                }) {
                    let stopping = model.pictures.stopRequested
                    Button(t(stopping ? "main.stopping" : "gear.stopPictures")) { model.pictures.stopCapture() }
                        .buttonStyle(PillButtonStyle(compact: true))
                        .disabled(stopping)
                }
            }
        }
        .card()
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundColor(.label)
            TextField(t("main.search"), text: $model.query)
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size: 13))
                .foregroundColor(.text)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .frame(height: 32)
        .background(Capsule().fill(Color.inset))
        .background(findShortcut)
    }

    /// ⌘F. SwiftUI's focus API starts at macOS 12, so the field is found in the window.
    private var findShortcut: some View {
        Button("") { Self.focusSearch(in: NSApp.keyWindow?.contentView) }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
            .accessibilityHidden(true)
    }

    /// The first text field from the top of the window is the search.
    @discardableResult
    private static func focusSearch(in view: NSView?) -> Bool {
        guard let view = view else { return false }
        if let field = view as? NSTextField, field.isEditable {
            return field.window?.makeFirstResponder(field) ?? false
        }
        return view.subviews.contains { focusSearch(in: $0) }
    }

    private var viewToggle: some View {
        HStack(spacing: 2) {
            viewButton(.list, icon: "list.bullet", help: "view.list")
            viewButton(.cards, icon: "square.grid.2x2", help: "view.cards")
        }
        .padding(2)
        .background(Capsule().fill(Color.inset))
    }

    private func viewButton(_ mode: PluginViewMode, icon: String, help: String) -> some View {
        Button {
            withAnimation(Motion.reduced ? nil : .easeOut(duration: 0.2)) { viewMode = mode }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(viewMode == mode ? .text : .label)
                .frame(width: 28, height: 28)
                .background(Circle().fill(viewMode == mode ? Color.raised : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(PointerButtonStyle())
        .help(t(help))
        .accessibilityLabel(t(help))
        .accessibilityAddTraits(viewMode == mode ? .isSelected : [])
    }

    private var filters: some View {
        HStack(spacing: 6) {
            filterPill(.all, "filter.all")
            // Stays while it's the filter, or the list would be empty with nothing lit to say why
            if model.count(.problems) > 0 || model.filter == .problems { filterPill(.problems, "filter.problems") }
            if model.usesFL { filterPill(.notInFL, "filter.notInFL") }
            // Shown only once they find something
            if model.count(.new) > 0 { filterPill(.new, "filter.new") }
            if model.count(.duplicates) > 0 { filterPill(.duplicates, "filter.duplicates") }
            if model.count(.disabled) > 0 { filterPill(.disabled, "filter.disabled") }
            if !model.labels.allTags.isEmpty { tagsMenu }
        }
    }


    /// The user's tags as a pill that opens a menu; it shows the tag while one is the filter.
    private var tagsMenu: some View {
        var active: String?
        if case .tag(let tag) = model.filter { active = tag }
        return Menu {
            ForEach(model.labels.allTags, id: \.tag) { item in
                Button(item.tag + "  (\(item.count))") { model.filter = active == item.tag ? .all : .tag(item.tag) }
            }
        } label: {
            Text(active ?? t("filter.tags"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(active == nil ? .text : .white)
        }
        .menuStyle(BorderlessButtonMenuStyle())
        .pointerCursor()
        .fixedSize()
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(Group { if active != nil { accentGradient } else { Color.raised } })
        .clipShape(Capsule())
    }

    private func filterPill(_ filter: CatalogFilter, _ key: String) -> some View {
        FilterPill(title: t(key), count: model.count(filter), isOn: model.filter == filter) {
            model.filter = filter
        }
    }

    /// Things needed now and then: a full recheck, the AU cache, removed favourites, settings.
    private var gearMenu: some View {
        Menu {
            Button(t("gear.recheck")) { model.manager.recheckAll() }
            Button(t("fix.resetAU")) { model.manager.apply(.resetAUCache, for: nil) }
                .disabled(model.manager.busy)
            if model.pictures.capturingAll {
                Button(t("gear.stopPictures")) { model.pictures.stopCapture() }
            } else {
                Button(t("gear.allPictures")) { model.captureAllPictures() }
                    .help(t("pictures.networkHint"))
                    .disabled(model.pictures.busy || (model.shotTargets.isEmpty && model.wavesShots.isEmpty))
                if model.showsAuthorTools {
                    Button(t("gear.exportPictures")) { model.exportPicturesForDatabase() }
                        .disabled(model.pictures.busy)
                }
                if model.failedShots > 0 {
                    Button(t("gear.retryPictures", model.failedShots)) { model.retryFailedPictures() }
                        .disabled(model.pictures.busy)
                }
            }
            if model.usesFL {
                Button(t("gear.restore")) { model.whenFLClosed { model.favorites.restore() } }
                    .disabled(!model.favorites.canRestore)
            }
            Menu(t("gear.export")) {
                ForEach(ExportFormat.allCases, id: \.self) { format in
                    Button(t("export." + format.rawValue)) { model.export(as: format) }
                }
            }
            Divider()
            Button(t("gear.settings")) { openSettings() }
        } label: {
            // Invisible: the system menu keeps room for an arrow, which would push a visible
            // label off-centre, and it ignores the label's colour
            Image(nsImage: NSImage(size: NSSize(width: 32, height: 32)))
        }
        .menuStyle(BorderlessButtonMenuStyle(showsMenuIndicator: false))
        .pointerCursor { gearHovered = $0 }
        .frame(width: 32, height: 32)
        .background(ZStack {
            Circle().fill(gearHovered ? Color.inset : Color.raised)
            Image(systemName: "gearshape")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(gearHovered ? .text : .label)
        })
        .contentShape(Circle())
        .accessibilityLabel(t("gear.menu"))
    }

    private func openSettings() {
        // The app menu's own Settings… item (⌘,). macOS 14 made the showSettingsWindow: selector
        // do nothing, and SettingsLink doesn't exist before it; this item works on every version
        guard let menu = NSApp.mainMenu?.items.first?.submenu,
              let item = menu.items.firstIndex(where: { $0.keyEquivalent == "," }) else { return }
        menu.performActionForItem(at: item)
    }
}
