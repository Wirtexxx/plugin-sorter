import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// One plugin in the list. A click opens its details right in place: what's wrong, what can be done,
/// its formats, its picture in FL and the developer's data.
struct PluginRowView: View, Equatable {
    let row: CatalogRow
    /// Not observed: the list hands every row its `state`, and a row is drawn again only when that changes.
    let model: AppModel
    let state: RowState
    let t: L10n

    static func == (a: PluginRowView, b: PluginRowView) -> Bool { a.state == b.state }

    static let spacing: CGFloat = 14
    static let ledWidth: CGFloat = 10
    static let formatsWidth: CGFloat = 220
    static let starWidth: CGFloat = 28
    static let categoryWidth: CGFloat = 120
    static let sizeWidth: CGFloat = 70

    @State private var hovered = false
    private var isExpanded: Bool { model.expanded == row.id }
    private var manager: ManagerLibrary { model.manager }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summary
            if isExpanded {
                PluginDetailsView(row: row, model: model, t: t)
                    .padding(.leading, Self.ledWidth + Self.spacing + 14)
                    .padding(.trailing, 14)
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(isExpanded || hovered ? Color.inset : Color.clear))
        .overlay(LabelStripe(color: model.labelColor(of: row)).padding(.vertical, 8), alignment: .leading)
        .onHover { hovered = $0 && !SmoothScrollView.isScrolling }
    }

    // MARK: - Summary line

    private var summary: some View {
        HStack(spacing: Self.spacing) {
            LED(level: model.level(of: row), running: isRunning, label: t.level(model.level(of: row))).frame(width: Self.ledWidth)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(row.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(row.isStale ? .label : .text)
                        .lineLimit(1)
                    if model.isNew(row) { NewBadge(t: t) }
                    // The row opens with a click anywhere; this is the way in for the keyboard and VoiceOver
                    Button(action: toggle) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.label)
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PointerButtonStyle())
                    .accessibilityLabel(t(isExpanded ? "row.close" : "row.open"))
                }
                Text(row.vendor)
                    .font(.system(size: 12))
                    .foregroundColor(.label)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            formats.frame(width: Self.formatsWidth, alignment: .trailing)
            if model.usesFL {
                PluginStar(row: row, model: model, t: t).frame(width: Self.starWidth)
                PluginCategoryMenu(row: row, model: model, t: t).frame(width: Self.categoryWidth, alignment: .leading)
            }
            Text(size)
                .font(.system(size: 12))
                .foregroundColor(.label)
                .frame(width: Self.sizeWidth, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .opacity(row.plugin?.isDisabled == true ? 0.45 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
    }

    private func toggle() {
        withAnimation(Motion.reduced ? nil : .easeOut(duration: 0.2)) {
            model.expanded = isExpanded ? nil : row.id
        }
    }

    private var isRunning: Bool {
        row.plugin?.bundles.contains { manager.state(of: $0) == .running } ?? false
    }

    private var size: String {
        let bytes = model.size(of: row)
        return bytes > 0 ? formatBytes(bytes) : ""
    }

    private var formats: some View {
        HStack(spacing: 4) {
            if let plugin = row.plugin {
                ForEach(plugin.bundles) { bundle in
                    FormatPill(text: bundle.format.rawValue, level: manager.state(of: bundle).level)
                }
            } else if !row.isStale {
                // Installed outside /Library/Audio/Plug-Ins: the formats FL found
                ForEach(row.entries) { entry in FormatPill(text: entry.shortFormat, level: nil) }
            }
        }
    }

}
