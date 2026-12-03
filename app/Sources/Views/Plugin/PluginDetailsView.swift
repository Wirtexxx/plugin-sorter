import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// What's known about one plugin and what can be done with it: in place in the list, or narrow
/// (`compact`) in the panel beside the cards.
struct PluginDetailsView: View {
    let row: CatalogRow
    @ObservedObject var model: AppModel
    let t: L10n
    var compact = false

    /// A license form is open: switching tabs would throw away what's typed in it.
    @State private var editingLicense = false

    var manager: ManagerLibrary { model.manager }
    private var isRunning: Bool {
        row.plugin?.bundles.contains { manager.state(of: $0) == .running } ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if row.isStale {
                problem(t("row.stale")) {
                    Button(t("row.removeFromFL")) { model.whenFLClosed { model.favorites.remove(row.favorites) } }
                        .buttonStyle(PillButtonStyle(primary: true))
                }
            } else {
                // Never behind a tab: whatever tab is open, a problem stays in sight
                if let plugin = row.plugin { notices(plugin) }
                if DetailsTab.available(for: row).count > 1 { tabBar }
                tabContent
                if let plugin = row.plugin { actionBar(plugin) }
            }
        }
    }

    @ViewBuilder private func notices(_ plugin: ManagedPlugin) -> some View {
        if plugin.isDisabled {
            Text(t("row.disabledNote")).font(.system(size: 12)).foregroundColor(.label)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let text = problemText(plugin) {
            problem(text) {
                ForEach(plugin.activeBundles.flatMap(manager.fixes)) { fix in
                    Button(t.fix(fix)) { model.whenHostsClosed { manager.apply(fix, for: plugin) } }
                        .buttonStyle(PillButtonStyle(primary: true))
                        .disabled(manager.busy)
                }
                supportButtons(plugin)
            }
        }
    }

    // MARK: Tabs

    private var selectedTab: DetailsTab? { DetailsTab.resolved(model.detailsTab, for: row) }

    private var tabBar: some View {
        HStack(spacing: compact ? 12 : 18) {
            ForEach(DetailsTab.available(for: row)) { tab in
                Button { model.detailsTab = tab } label: { tabLabel(tab) }
                    .buttonStyle(PointerButtonStyle())
            }
            Spacer(minLength: 0)
        }
        .overlay(Rectangle().fill(Color.raised).frame(height: 1), alignment: .bottom)
        .disabled(editingLicense)
        .opacity(editingLicense ? 0.5 : 1)
    }

    private func tabLabel(_ tab: DetailsTab) -> some View {
        let selected = tab == selectedTab
        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(t("tab.\(tab.rawValue)"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(selected ? .text : .label)
                    .fixedSize()
                tabHint(tab)
            }
            Rectangle().fill(selected ? Color.accent : Color.clear).frame(height: 2)
        }
        .fixedSize(horizontal: true, vertical: false)
        .contentShape(Rectangle())
    }

    /// What a closed tab holds, so a tag or a license isn't out of mind just because it's out of sight.
    @ViewBuilder private func tabHint(_ tab: DetailsTab) -> some View {
        if let plugin = row.plugin {
            if tab == .tags, case let count = model.labels.labels(of: plugin.key).tags.count, count > 0 {
                Text("\(count)").font(.system(size: 11)).foregroundColor(.label)
            } else if tab == .license, model.vault.hasLicense(plugin.key) {
                Circle().fill(Color.accent).frame(width: 5, height: 5)
            }
        }
    }

    @ViewBuilder private var tabContent: some View {
        switch selectedTab {
        case .files:
            if let plugin = row.plugin {
                VStack(alignment: .leading, spacing: 14) {
                    bundles(plugin)
                    vendorData(plugin)
                }
            }
        case .fl:
            flSection
        case .tags:
            if let plugin = row.plugin { tagsSection(plugin) }
        case .license:
            if let plugin = row.plugin {
                LicenseSection(plugin: plugin, model: model, t: t, compact: compact, editing: $editingLicense)
            }
        case nil:
            EmptyView()
        }
    }

    /// Buttons side by side, or one under another where they wouldn't fit.
    @ViewBuilder private func flow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if compact {
            VStack(alignment: .leading, spacing: 6) { content() }
        } else {
            HStack(spacing: 8) { content() }
        }
    }

    private func problem<Actions: View>(_ text: String, @ViewBuilder actions: () -> Actions) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(Color(hex: 0xFFB3BB))
                .fixedSize(horizontal: false, vertical: true)
            flow { actions() }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.danger.opacity(0.1)))
    }

    /// The problems of the plugin's formats in plain words, nil when there are none.
    private func problemText(_ plugin: ManagedPlugin) -> String? {
        let lines = plugin.activeBundles.flatMap { bundle -> [String] in
            guard case .done(let issues) = manager.state(of: bundle) else { return [] }
            return issues.map { "\(bundle.format.rawValue): \(t.issue($0))" }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// What can be done with the plugin, the same on every tab.
    private func actionBar(_ plugin: ManagedPlugin) -> some View {
        flow {
            actions(plugin)
            if !compact { Spacer(minLength: 0) }
            moreMenu(plugin)
        }
    }

    @ViewBuilder private func actions(_ plugin: ManagedPlugin) -> some View {
        Button(t("mgr.reveal")) { NSWorkspace.shared.activateFileViewerSelecting(plugin.bundles.map(\.url)) }
            .buttonStyle(PillButtonStyle())
        Button(t("row.recheck")) { manager.recheck([plugin]) }
            .buttonStyle(PillButtonStyle())
            .disabled(isRunning)
        Button(t(plugin.isDisabled ? "row.enable" : "row.disable")) { toggleDisabled(plugin) }
            .buttonStyle(PillButtonStyle())
            .disabled(manager.busy)
    }

    /// Removing a plugin, a step away from the everyday buttons.
    private func moreMenu(_ plugin: ManagedPlugin) -> some View {
        Menu {
            Button(t("mgr.uninstall")) { model.uninstallTarget = plugin }
            Button(t("mgr.trashFiles")) { confirmTrash(plugin) }
        } label: {
            // Invisible, like the gear's: the system menu ignores the label's colour
            Image(nsImage: NSImage(size: NSSize(width: 36, height: 26)))
        }
        .menuStyle(BorderlessButtonMenuStyle(showsMenuIndicator: false))
        .pointerCursor()
        .frame(width: 36, height: 26)
        .background(ZStack {
            Capsule().fill(Color.raised)
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundColor(.text)
        })
        .contentShape(Capsule())
        .disabled(manager.busy)
        .help(t("row.more"))
        .accessibilityLabel(t("row.more"))
    }

    /// A draft for the developer's support: written in a mail, or copied for where mail isn't set up.
    @ViewBuilder private func supportButtons(_ plugin: ManagedPlugin) -> some View {
        Button(t("row.writeSupport")) { NSWorkspace.shared.open(supportDraft(plugin).mailto) }
            .buttonStyle(PillButtonStyle())
        Button(t("row.copyDraft")) {
            let draft = supportDraft(plugin)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(draft.subject + "\n\n" + draft.body, forType: .string)
        }
        .buttonStyle(PillButtonStyle())
    }

    private func supportDraft(_ plugin: ManagedPlugin) -> SupportDraft {
        var issues: [String: [Issue]] = [:]
        for bundle in plugin.activeBundles {
            if case .done(let found) = manager.state(of: bundle) { issues[bundle.id] = found }
        }
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let context = SupportContext(macOS: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
                                     cpu: PluginInventory.hostArch, appVersion: app)
        return SupportDraft.make(plugin: plugin, issues: issues, context: context)
    }

    // MARK: Tags

    private func tagsSection(_ plugin: ManagedPlugin) -> some View {
        let current = model.labels.labels(of: plugin.key)
        let unused = model.labels.allTags.map(\.tag).filter { tag in
            !current.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
        }
        return VStack(alignment: .leading, spacing: 8) {
            if !current.tags.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 6, alignment: .leading)],
                          alignment: .leading, spacing: 6) {
                    ForEach(current.tags, id: \.self) { tag in
                        HStack(spacing: 4) {
                            Text(tag).font(.system(size: 11, weight: .semibold)).foregroundColor(.text).lineLimit(1)
                            Button { model.labels.removeTag(tag, from: plugin.key) } label: {
                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundColor(.label)
                            }
                            .buttonStyle(PointerButtonStyle())
                            .help(t("tags.remove"))
                            .accessibilityLabel(t("tags.remove") + ": " + tag)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.raised))
                        .fixedSize()
                    }
                }
            }
            flow {
                NewTagField(placeholder: t("tags.add")) { model.labels.addTag($0, to: plugin.key) }
                if !unused.isEmpty {
                    Menu(t("tags.existing")) {
                        ForEach(unused, id: \.self) { tag in
                            Button(tag) { model.labels.addTag(tag, to: plugin.key) }
                        }
                    }
                    .menuStyle(BorderlessButtonMenuStyle())
                    .pointerCursor()
                    .fixedSize()
                }
            }
            HStack(spacing: 8) {
                ForEach(LabelColor.allCases, id: \.self) { color in
                    Button { model.labels.setColor(current.color == color ? nil : color, for: plugin.key) } label: {
                        Circle().fill(color.swatch).frame(width: 16, height: 16)
                            .overlay(Circle().stroke(Color.text, lineWidth: current.color == color ? 2 : 0).padding(-3))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PointerButtonStyle())
                    .help(current.color == color ? t("tags.noColor") : "")
                    .accessibilityLabel(color.rawValue)
                    .accessibilityAddTraits(current.color == color ? .isSelected : [])
                }
            }
        }
    }

    private func bundles(_ plugin: ManagedPlugin) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(plugin.bundles) { bundle in
                if compact {
                    compactBundle(bundle)
                } else {
                    HStack(spacing: 10) {
                        FormatPill(text: bundle.format.rawValue, level: manager.state(of: bundle).level)
                        Text(bundle.displayPath)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.text)
                            .lineLimit(1)
                        Text(state(bundle)).font(.system(size: 12)).foregroundColor(.label).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(bundle.archs.joined(separator: " · ")).font(.system(size: 11)).foregroundColor(.label)
                        if let size = manager.size(of: bundle) {
                            Text(formatBytes(size)).font(.system(size: 11)).foregroundColor(.label)
                        }
                    }
                }
            }
        }
    }

    private func compactBundle(_ bundle: PluginBundle) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                FormatPill(text: bundle.format.rawValue, level: manager.state(of: bundle).level)
                Text(state(bundle)).font(.system(size: 12)).foregroundColor(.label).lineLimit(1)
                Spacer(minLength: 0)
                if let size = manager.size(of: bundle) {
                    Text(formatBytes(size)).font(.system(size: 11)).foregroundColor(.label)
                }
            }
            Text(bundle.displayPath)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.text)
                .lineLimit(2)
            Text(bundle.archs.joined(separator: " · ")).font(.system(size: 11)).foregroundColor(.label)
        }
    }

    private func state(_ bundle: PluginBundle) -> String {
        switch manager.state(of: bundle) {
        case .unchecked:         return t("mgr.unchecked")
        case .running:           return t("mgr.checking") + "…"
        case .done(let issues):  return issues.isEmpty ? t("mgr.works") : t("filter.problems")
        }
    }
}
