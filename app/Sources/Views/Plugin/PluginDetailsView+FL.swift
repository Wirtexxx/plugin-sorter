import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension PluginDetailsView {
    // MARK: FL

    @ViewBuilder var flSection: some View {
        if compact {
            VStack(alignment: .leading, spacing: 14) {
                flFormats
                if let picture = model.picture(of: row) {
                    PictureWell(plugin: picture, model: model, t: t, compact: true)
                }
            }
        } else {
            HStack(alignment: .top, spacing: 18) {
                flFormats
                if let picture = model.picture(of: row) {
                    PictureWell(plugin: picture, model: model, t: t)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var flFormats: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t("row.inFL")).font(.system(size: 12, weight: .semibold)).foregroundColor(.label)
            HStack(spacing: 4) {
                ForEach(row.entries) { entry in
                    let on = model.isFavorite(entry)
                    Button { model.toggle(entry) } label: {
                        FormatPill(text: pillText(entry), level: nil, filled: on)
                    }
                    .buttonStyle(PointerButtonStyle())
                    .disabled(model.favorites.busy)
                }
            }
            .help(t("row.formatsHint"))
        }
    }

    /// A joined Mono/Stereo row names the channel; the format only matters when there's more than one.
    private func pillText(_ entry: InstalledEntry) -> String {
        guard !row.variants.isEmpty, let variant = ChannelVariant.split(entry.name).variant else { return entry.shortFormat }
        return Set(row.entries.map(\.format)).count > 1 ? variant + " · " + entry.shortFormat : variant
    }

    @ViewBuilder func vendorData(_ plugin: ManagedPlugin) -> some View {
        if let folders = manager.vendorData[plugin.vendor], !folders.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(t("mgr.vendorData")).font(.system(size: 12, weight: .semibold)).foregroundColor(.label)
                ForEach(folders, id: \.self) { folder in
                    if compact {
                        VStack(alignment: .leading, spacing: 4) {
                            folderPath(folder).lineLimit(2)
                            HStack(spacing: 10) {
                                folderSize(folder)
                                Spacer()
                                revealButton(folder)
                            }
                        }
                    } else {
                        HStack(spacing: 10) {
                            folderPath(folder).lineLimit(1)
                            Spacer()
                            folderSize(folder)
                            revealButton(folder)
                        }
                    }
                }
            }
            .onAppear { manager.measure(folders) }
        }
    }

    private func folderPath(_ folder: URL) -> some View {
        Text(folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
            .font(.system(size: 11, design: .monospaced))
            .foregroundColor(.text)
    }

    private func folderSize(_ folder: URL) -> some View {
        Text(manager.folderSizes[folder].map(formatBytes) ?? "…").font(.system(size: 11)).foregroundColor(.label)
    }

    private func revealButton(_ folder: URL) -> some View {
        Button(t("mgr.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            .buttonStyle(PillButtonStyle())
    }

    /// Turning off asks first: open projects lose the plugin. Both ways wait for the hosts to be closed.
    func toggleDisabled(_ plugin: ManagedPlugin) {
        if plugin.isDisabled {
            model.whenHostsClosed { manager.setDisabled(plugin, false) }
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = t("row.disable") + ": " + plugin.name
        alert.informativeText = t("row.disableInfo")
        alert.addButton(withTitle: t("row.disable"))
        alert.addButton(withTitle: t("mgr.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.whenHostsClosed { manager.setDisabled(plugin, true) }
    }

    func confirmTrash(_ plugin: ManagedPlugin) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = t("mgr.confirm", plugin.name)
        alert.informativeText = t("mgr.confirmInfo") + "\n\n" + plugin.bundles.map(\.displayPath).joined(separator: "\n")
        alert.addButton(withTitle: t("mgr.trash"))
        alert.addButton(withTitle: t("mgr.cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            model.whenHostsClosed { manager.trash(plugin.bundles) }
        }
    }
}
