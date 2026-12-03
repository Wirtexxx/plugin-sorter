import SwiftUI
import AppKit

/// How the window shows the plugins. The raw value is what's remembered between launches.
enum PluginViewMode: String {
    case list, cards
}

/// The whole window: header with search and filters, every plugin, and the tasks below.
struct MainView: View {
    @ObservedObject var model: AppModel
    let t: L10n

    @State var gearHovered = false
    /// The banner on screen is shown in full.
    @State var bannerOpen = false
    /// Width of the card grid, measured: the columns are laid out from it.
    @State var gridWidth: CGFloat = 0
    /// The width the columns will take once the window stops changing.
    @State var pendingGridWidth: DispatchWorkItem?
    @AppStorage("viewMode") var viewMode: PluginViewMode = .list

    var body: some View {
        VStack(spacing: 10) {
            header
            if let banner = model.banner { bannerView(banner) }
            // The panel lies over the list's right edge: the cards keep their width, so opening it lays nothing out again
            list.frame(minWidth: 0, maxWidth: .infinity)
                .overlay(Group {
                    if let row = panelRow {
                        PluginDetailPanel(row: row, model: model, t: t)
                            .id(row.id)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }, alignment: .trailing)
            TasksView(model: model, t: t)
        }
        .animation(Motion.reduced ? nil : .easeOut(duration: 0.2), value: model.banner?.id)
        .animation(Motion.reduced ? nil : .easeOut(duration: 0.2), value: panelRow == nil)
        .animation(Motion.reduced ? nil : .easeOut(duration: 0.2), value: model.tasksAllDone)
        .sheet(isPresented: $model.showFolderSheet) {
            FolderSortSheet(model: model, t: t)
        }
        .sheet(isPresented: $model.showCleanupSheet) {
            CleanupSheet(model: model, t: t)
        }
        .sheet(item: $model.uninstallTarget) { plugin in
            UninstallSheet(plugin: plugin, model: model, t: t)
        }
    }

    /// The plugin open in the panel. Only the cards have one; the list opens plugins in place. Gone when
    /// a filter or the Trash takes the plugin away.
    private var panelRow: CatalogRow? {
        guard viewMode == .cards, let id = model.expanded else { return nil }
        return model.rows.first { $0.id == id }
    }
}
