import SwiftUI
import AppKit

extension MainView {
    // MARK: - List

    var list: some View {
        let rows = model.rows
        return VStack(spacing: 0) {
            if model.filter == .duplicates { cleanupBar }
            if model.filter == .new { newBar }
            if viewMode == .list { columnHeaders } else { cardHeaders }
            if rows.isEmpty {
                emptyList
            } else {
                ScrollView {
                    Group {
                        if viewMode == .list {
                            LazyVStack(spacing: 2) {
                                ForEach(rows) { row in
                                    PluginRowView(row: row, model: model, state: model.state(of: row), t: t).equatable()
                                }
                            }
                        } else {
                            cardColumns(rows)
                                .padding(.top, 6)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, sideInset)
                    .padding(.bottom, 8)
                    .background(SmoothScroll())
                }
                // Exactly the width it's given, whatever the cards inside ask for: columns as wide as the last
                // measure would keep the grid from shrinking, and opening the panel would push the window's
                // content past its edges. Measured here, less the side padding: the width the columns share
                .frame(minWidth: 0, maxWidth: .infinity)
                .background(GeometryReader { geo in
                    Color.clear
                        .onAppear { gridWidth = max(0, geo.size.width - 2 * sideInset) }
                        .onChange(of: geo.size.width) { settleGridWidth(max(0, $0 - 2 * sideInset)) }
                })
                // Only the fades are clipped, or they'd paint over the card's rounded corners.
                // A clip on the list itself would mask all of it in every frame of the scroll.
                .overlay(VStack(spacing: 0) {
                    edgeFade(.top)
                    Spacer(minLength: 0)
                    edgeFade(.bottom)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .allowsHitTesting(false))
            }
        }
        .frame(maxHeight: .infinity)
        .card()
    }

    /// While the window is dragged the columns wait for it to pause: laying every card out again in each frame
    /// of the drag is what made it stutter.
    private func settleGridWidth(_ width: CGFloat) {
        pendingGridWidth?.cancel()
        let work = DispatchWorkItem { gridWidth = width }
        pendingGridWidth = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// Space at the list's sides: more around the cards, which have no boxes to set them apart.
    private var sideInset: CGFloat { viewMode == .cards ? 14 : 8 }

    /// Cards in equal-width columns, each the shape of its picture; the next card goes to the shortest column.
    @ViewBuilder
    private func cardColumns(_ rows: [CatalogRow]) -> some View {
        if gridWidth > 0 {
            // Wide gaps: the pictures stand on the page, not in a grid of boxes
            let gap: CGFloat = 16, lineGap: CGFloat = 18
            let count = Masonry.columnCount(width: gridWidth, spacing: gap)
            let columnWidth = (gridWidth - gap * CGFloat(count - 1)) / CGFloat(count)
            let shapes = rows.map { model.cardShape(of: $0) }
            // The picture, then the name under it at a fixed height
            let heights = rows.indices.map { columnWidth / shapes[$0].card + PluginCardView.captionHeight(rows[$0]) }
            let columns = Masonry.columns(heights: heights, count: count, spacing: lineGap)
            // Each column's last cards grow a little so the gallery ends on one line
            let extra = Masonry.bottomFill(heights: heights, columns: columns, spacing: lineGap)
            let ratios = Dictionary(rows.indices.map { index in
                (rows[index].id, columnWidth / (columnWidth / shapes[index].card + extra[index]))
            }, uniquingKeysWith: { first, _ in first })
            // Cards go by their row, so a filter moves them instead of handing each slot another plugin
            HStack(alignment: .top, spacing: gap) {
                ForEach(0..<count, id: \.self) { c in
                    LazyVStack(spacing: lineGap) {
                        ForEach(columns[c].map { rows[$0] }) { row in
                            let shape = model.cardShape(of: row)
                            PluginCardView(row: row, model: model, state: model.state(of: row), t: t,
                                           ratio: ratios[row.id] ?? shape.card, pictureRatio: shape.picture).equatable()
                        }
                    }
                    // Share the width rather than hold the measured one, so the grid can always shrink
                    .frame(minWidth: 0, maxWidth: .infinity)
                }
            }
        }
    }

    /// Says why there's nothing, and offers the way back when a search or filter is the reason.
    @ViewBuilder private var emptyList: some View {
        VStack(spacing: 12) {
            switch EmptyList(query: model.query, filter: model.filter, plugins: model.allRows.count) {
            case .noMatches:
                Text(t("main.empty")).font(.system(size: 13)).foregroundColor(.label)
                Button(t("main.clearFilters")) { model.clearFilters() }.buttonStyle(PillButtonStyle())
            case .noPlugins:
                Text(t("main.noPlugins")).font(.system(size: 13)).foregroundColor(.label)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Above the list while the duplicates filter is on: how much there is to clean and a way to do it.
    private var cleanupBar: some View {
        let findings = model.findings
        let bytes = findings.reduce(0) { $0 + model.size(of: $1) }
        return HStack(spacing: 12) {
            Text(t("cleanup.found", findings.count, formatBytes(bytes)))
                .font(.system(size: 13)).foregroundColor(.text)
            Spacer()
            Button(t("cleanup.review")) { model.showCleanupSheet = true }
                .buttonStyle(PillButtonStyle(primary: true))
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
    }

    /// Above the list while the new filter is on: the marks stay until they are cleared here.
    private var newBar: some View {
        HStack {
            Spacer()
            Button(t("new.markSeen")) { model.markAllSeen() }
                .buttonStyle(PillButtonStyle(primary: true))
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
    }

    /// Rows melt into the card's edge instead of being cut off by it.
    private func edgeFade(_ edge: UnitPoint) -> some View {
        LinearGradient(gradient: Gradient(colors: [Color.panel, Color.panel.opacity(0)]),
                       startPoint: edge, endPoint: edge == .top ? .bottom : .top)
            .frame(height: 12)
            .allowsHitTesting(false)
    }

    private var columnHeaders: some View {
        HStack(spacing: PluginRowView.spacing) {
            Color.clear.frame(width: PluginRowView.ledWidth, height: 1)
            sortHeader(t("col.plugin"), .name).frame(maxWidth: .infinity, alignment: .leading)
            header(t("col.formats")).frame(width: PluginRowView.formatsWidth, alignment: .trailing)
            if model.usesFL {
                header("FL").frame(width: PluginRowView.starWidth)
                header(t("col.category")).frame(width: PluginRowView.categoryWidth, alignment: .leading)
            }
            sortHeader(t("col.size"), .size).frame(width: PluginRowView.sizeWidth, alignment: .trailing)
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }

    /// The list's column titles sort it; the cards have no columns, so only the sorting stays.
    private var cardHeaders: some View {
        HStack(spacing: PluginRowView.spacing) {
            sortHeader(t("col.plugin"), .name)
            sortHeader(t("col.size"), .size)
            Spacer()
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }

    func header(_ text: String) -> some View {
        Text(text.uppercased()).caption()
    }

    private func sortHeader(_ text: String, _ sort: CatalogSort) -> some View {
        Button { model.sort = sort } label: {
            HStack(spacing: 4) {
                Text(text.uppercased()).caption(model.sort == sort ? .text : .label)
                if model.sort == sort {
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundColor(.text)
                }
            }
        }
        .buttonStyle(PointerButtonStyle())
    }
}
