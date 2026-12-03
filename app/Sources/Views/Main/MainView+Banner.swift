import SwiftUI
import AppKit

extension MainView {
    // MARK: - Result banner

    func bannerView(_ banner: Banner) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon(of: banner))
                .font(.system(size: 16))
                .foregroundColor(color(of: banner))
                .accessibilityHidden(true)
            let message = text(of: banner)
            Text(message)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.text)
                .lineLimit(bannerOpen ? nil : 2)
                .fixedSize(horizontal: false, vertical: bannerOpen)
            Spacer()
            // A long error is what's needed to report it, so it can be read in full
            if message.count > 120 || message.contains("\n") {
                Button(t(bannerOpen ? "banner.less" : "banner.more")) { bannerOpen.toggle() }
                    .buttonStyle(PillButtonStyle())
            }
            if let undo = banner.undo {
                Button(t("task.undo")) {
                    model.banner = nil
                    undo()
                }
                .buttonStyle(PillButtonStyle())
            }
            Button { model.banner = nil } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundColor(.label)
            }
            .buttonStyle(PointerButtonStyle())
            .help(t("banner.close"))
            .accessibilityLabel(t("banner.close"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16)
            .fill(banner.tone == .error ? Color.danger.opacity(0.14) : banner.tone == .info ? Color.raised : Color.mint.opacity(0.1)))
        .transition(.opacity)
        .onChange(of: banner.id) { _ in bannerOpen = false }
    }

    private func icon(of banner: Banner) -> String {
        switch banner.tone {
        case .success: return "checkmark.circle.fill"
        case .info:    return "info.circle.fill"
        case .error:   return "exclamationmark.triangle.fill"
        }
    }

    private func color(of banner: Banner) -> Color {
        switch banner.tone {
        case .success: return .mint
        case .info:    return .label
        case .error:   return .danger
        }
    }

    private func text(of banner: Banner) -> String {
        switch banner.source {
        case .sorter(let status):    return t.status(status)
        case .pictures(let status):  return t.flStatus(status) + (isDone(status) ? " · " + t("fl.restart") : "")
        case .manager(let status):   return t.managerStatus(status)
        case .favorites(let status): return t.favoritesStatus(status)
        }
    }

    private func isDone(_ status: FLStatus) -> Bool {
        if case .done = status { return true }
        return false
    }
}
