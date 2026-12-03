import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// A format as a small capsule, coloured by its check result; filled when it's an FL favourite.
struct FormatPill: View {
    let text: String
    let level: CheckState.Level?
    var filled = false

    var body: some View {
        let color: Color = {
            switch level {
            case .warning?: return .amber
            case .failed?:  return .danger
            default:        return .label
            }
        }()
        return Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(filled ? .white : color)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Group { if filled { accentGradient } else { Color.raised } })
            .clipShape(Capsule())
    }
}

/// The plugin's picture in FL's browser: drop an image on it, or retake, make a card, remove ours.
struct PictureWell: View {
    let plugin: FLPlugin
    @ObservedObject var model: AppModel
    let t: L10n
    /// Only the buttons: the panel shows the picture above them and takes the drop there.
    var compact = false
    @State private var targeted = false
    @State private var image: NSImage?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if !compact { well }
            VStack(alignment: .leading, spacing: 6) {
                Text(t("row.picture")).font(.system(size: 12, weight: .semibold)).foregroundColor(.label)
                pictureButtons
            }
            .disabled(model.pictures.busy)
        }
    }

    private func loadImage() {
        guard plugin.hasPicture else { return }
        _ = PictureLoader.shared.load(plugin.picture, maxPixels: PictureSize.pixels(points: 160)) { image = $0 }
    }

    private var well: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.chassis)
            if plugin.hasPicture, let image = image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).padding(4)
            } else {
                Text(t("row.dropHint")).font(.system(size: 11)).foregroundColor(.label).multilineTextAlignment(.center)
                    .padding(8)
            }
        }
        .frame(width: 150, height: 76)
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(targeted ? Color.accent : .clear, style: StrokeStyle(lineWidth: 2, dash: [5, 3])))
        // Read off the main thread, and again when a job may have rewritten it
        .onAppear(perform: loadImage)
        .onChange(of: model.pictures.busy) { if !$0 { loadImage() } }
        .onDrop(of: [UTType.fileURL], isTargeted: $targeted) { providers in
            guard let provider = providers.first else { return false }
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                DispatchQueue.main.async { model.whenFLClosed { model.pictures.setCustom(plugin, image: url) } }
            }
            return true
        }
    }

    @ViewBuilder private var pictureButtons: some View {
        let retake = Button(t("fl.retake")) { model.whenFLClosed { model.pictures.generate([plugin], screenshots: true) } }
        let card = Button(t("fl.useCard")) { model.whenFLClosed { model.pictures.generate([plugin], screenshots: false) } }
        let pick = Button(t("fl.choose")) { choose() }
        let remove = Button(t("fl.remove")) { model.whenFLClosed { model.pictures.remove([plugin]) } }
        if compact {
            VStack(alignment: .leading, spacing: 6) {
                retake.buttonStyle(PillButtonStyle())
                card.buttonStyle(PillButtonStyle())
                pick.buttonStyle(PillButtonStyle())
                if plugin.source != nil { remove.buttonStyle(PillButtonStyle(destructive: true)) }
            }
        } else {
            HStack(spacing: 6) {
                retake.buttonStyle(PillButtonStyle())
                card.buttonStyle(PillButtonStyle())
            }
            HStack(spacing: 6) {
                pick.buttonStyle(PillButtonStyle())
                if plugin.source != nil { remove.buttonStyle(PillButtonStyle(destructive: true)) }
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            model.whenFLClosed { model.pictures.setCustom(plugin, image: url) }
        }
    }
}

/// The plugin's license: nothing is read from the Keychain until the user asks to see or copy it.
struct LicenseSection: View {
    let plugin: ManagedPlugin
    @ObservedObject var model: AppModel
    let t: L10n
    var compact = false
    /// Set while the form is open.
    @Binding var editing: Bool

    /// The license on screen after "Show".
    @State private var revealed: License?
    /// The form, while adding or editing.
    @State private var draft: License?
    /// Redraws after a change: the vault isn't observable.
    @State private var version = 0

    private var vault: LicenseVault { model.vault }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if draft != nil {
                form
            } else if vault.hasLicense(plugin.key) {
                saved
            } else {
                Button(t("license.add")) { draft = License() }.buttonStyle(PillButtonStyle())
            }
        }
        .id(version)
        .onChange(of: draft != nil) { editing = $0 }
    }

    private var saved: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let license = revealed {
                VStack(alignment: .leading, spacing: 4) {
                    Text(license.serial).font(.system(size: 12, design: .monospaced)).foregroundColor(.text)
                    if !license.email.isEmpty { Text(license.email).font(.system(size: 12)).foregroundColor(.label) }
                    if !license.note.isEmpty { Text(license.note).font(.system(size: 12)).foregroundColor(.label) }
                }
            } else {
                Text("••••••••••").font(.system(size: 13)).foregroundColor(.label)
            }
            buttons
        }
    }

    @ViewBuilder private var buttons: some View {
        let show = Button(revealed == nil ? t("license.show") : t("license.hide")) { toggleReveal() }
        let copy = Button(t("license.copy")) { copySerial() }
        let edit = Button(t("license.edit")) { startEditing() }
        let delete = Button(t("license.delete")) { confirmDelete() }.buttonStyle(PillButtonStyle(destructive: true))
        if compact {
            VStack(alignment: .leading, spacing: 6) {
                show.buttonStyle(PillButtonStyle())
                copy.buttonStyle(PillButtonStyle())
                edit.buttonStyle(PillButtonStyle())
                delete
            }
        } else {
            HStack(spacing: 8) {
                show.buttonStyle(PillButtonStyle())
                copy.buttonStyle(PillButtonStyle())
                edit.buttonStyle(PillButtonStyle())
                delete
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 6) {
            field("license.serial", \.serial)
            field("license.email", \.email)
            field("license.note", \.note)
            Text(t("license.hint")).font(.system(size: 11)).foregroundColor(.label)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(t("license.save")) { save() }.buttonStyle(PillButtonStyle(primary: true))
                Button(t("mgr.cancel")) { draft = nil }.buttonStyle(PillButtonStyle())
            }
        }
    }

    private func field(_ title: String, _ path: WritableKeyPath<License, String>) -> some View {
        TextField(t(title), text: Binding(get: { draft?[keyPath: path] ?? "" }, set: { draft?[keyPath: path] = $0 }))
            .textFieldStyle(PlainTextFieldStyle())
            .font(.system(size: 12))
            .foregroundColor(.text)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(Color.raised))
    }

    // MARK: Actions

    private func toggleReveal() {
        if revealed != nil { revealed = nil; return }
        do { revealed = try vault.license(plugin.key) } catch { model.report(error) }
    }

    private func copySerial() {
        do {
            if let license = try vault.license(plugin.key) { model.copySecret(license.serial) }
        } catch { model.report(error) }
    }

    private func startEditing() {
        do { draft = try vault.license(plugin.key) ?? License() } catch { model.report(error) }
    }

    private func save() {
        guard let license = draft else { return }
        do {
            try vault.save(license, for: plugin.key)
            draft = nil
            revealed = nil
            version += 1
            model.objectWillChange.send()  // the dot on the tab
        } catch { model.report(error) }
    }

    private func confirmDelete() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = t("license.confirm", plugin.name)
        alert.addButton(withTitle: t("license.delete"))
        alert.addButton(withTitle: t("mgr.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try vault.remove(plugin.key)
            revealed = nil
            version += 1
            model.objectWillChange.send()  // the dot on the tab
        } catch { model.report(error) }
    }
}
