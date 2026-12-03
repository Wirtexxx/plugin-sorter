import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension LabelColor {
    var swatch: Color {
        switch self {
        case .accent: return .accent
        case .mint:   return .mint
        case .amber:  return .amber
        case .danger: return .danger
        }
    }
}

/// The colour label: a strip at the edge, apart from the status lamp.
struct LabelStripe: View {
    let color: LabelColor?

    var body: some View {
        Capsule().fill(color?.swatch ?? .clear).frame(width: 3).opacity(color == nil ? 0 : 1)
    }
}

/// A text field that hands over its text on Return and empties itself.
struct NewTagField: View {
    let placeholder: String
    let onAdd: (String) -> Void
    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text, onCommit: {
            onAdd(text)
            text = ""
        })
        .textFieldStyle(PlainTextFieldStyle())
        .font(.system(size: 12))
        .foregroundColor(.text)
        .padding(.horizontal, 10)
        .frame(width: 120, height: 24)
        .background(Capsule().fill(Color.raised))
    }
}

/// Marks a plugin installed since the last "all seen".
struct NewBadge: View {
    let t: L10n

    var body: some View {
        Text(t("new.badge"))
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 6)
            .frame(height: 15)
            .background(Capsule().fill(Color.accent))
    }
}

/// The FL star: adds the plugin to FL's favourites or takes it out.
struct PluginStar: View {
    let row: CatalogRow
    let model: AppModel
    let t: L10n
    var size: CGFloat = 14

    var body: some View {
        Button { model.tapStar(row) } label: {
            Image(systemName: row.isFavorite ? "star.fill" : "star")
                .font(.system(size: size, weight: .semibold))
                .foregroundColor(row.isFavorite ? .accent : row.isKnownToFL ? .label : .dim)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PointerButtonStyle())
        .opacity(model.favorites.busy ? 0.5 : 1)
        .help(hint)
        .accessibilityLabel(hint)
    }
}

extension PluginStar {
    private var hint: String {
        row.isKnownToFL ? t(row.isFavorite ? "row.removeFavorite" : "row.addFavorite") : t("row.notSeen")
    }
}

/// The FL category of a favourite, as a menu of FL's folders.
struct PluginCategoryMenu: View {
    let row: CatalogRow
    let model: AppModel
    let t: L10n

    @ViewBuilder var body: some View {
        if row.isFavorite && !row.isStale {
            Menu {
                ForEach(FLCategories.folders(model.section(of: row)), id: \.self) { folder in
                    Button(folder) { model.setCategory(row, to: folder) }
                }
                Divider()
                Button(t("fav.noCategory")) { model.setCategory(row, to: nil) }
            } label: {
                Text(model.category(of: row) ?? t("fav.noCategory"))
                    .font(.system(size: 13))
                    .foregroundColor(model.category(of: row) == nil ? .label : .text)
            }
            .menuStyle(BorderlessButtonMenuStyle())
            .pointerCursor()
            .fixedSize()
            .disabled(model.favorites.busy)
        } else {
            Text("—").font(.system(size: 13)).foregroundColor(.dim).accessibilityHidden(true)
        }
    }
}
