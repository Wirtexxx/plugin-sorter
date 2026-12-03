import AppKit
import Combine
import UniformTypeIdentifiers

enum CatalogFilter: Hashable {
    case all, problems, notInFL, new, duplicates, disabled
    /// Plugins with this tag of the user's.
    case tag(String)
}

enum CatalogSort {
    case name, size
}

/// The result of an action, shown above the list. Kept as the library's status so it is put
/// into words in the language the window shows.
struct Banner: Identifiable {
    enum Source {
        case sorter(Status), pictures(FLStatus), manager(ManagerStatus), favorites(FavoritesStatus)
    }

    enum Tone { case success, info, error }

    let id = UUID()
    let source: Source
    let isError: Bool
    let undo: (() -> Void)?

    /// A cancel and a hint are neither a success nor a failure.
    var tone: Tone {
        if isError { return .error }
        switch source {
        case .sorter(.cancelled), .manager(.cancelled), .manager(.notSeenByFL): return .info
        default: return .success
        }
    }

    /// Errors stay until read, and results with an undo until decided on.
    var fades: Bool { !isError && undo == nil }
}

/// What the model needs from the world around it, and from the person in front of it.
struct Dialogs {
    enum Answer { case cancel, proceed, continueAndDontAsk }

    var hostsRunning: () -> [String] = { HostApps.running }
    var flRunning: () -> Bool = { FLStudio.isRunning }
    /// Title and text of a warning that can be silenced until the app quits.
    var ask: (String, String) -> Answer = Dialogs.alert

    private static func alert(_ title: String, _ text: String) -> Answer {
        let t = L10n(lang: Lang(rawValue: UserDefaults.standard.string(forKey: "language") ?? Lang.system.rawValue) ?? .en)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: t("flOpen.continue"))
        alert.addButton(withTitle: t("mgr.cancel"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = t("flOpen.dontAsk")
        guard alert.runModal() == .alertFirstButtonReturn else { return .cancel }
        return alert.suppressionButton?.state == .on ? .continueAndDontAsk : .proceed
    }
}

/// All a row shows, compared to tell whether it has to be drawn again. The rest of the window can change
/// as much as it likes: a check moving on to the next plugin touches two rows, not all of them.
struct RowState: Equatable {
    struct Pill: Equatable {
        let text: String
        let level: CheckState.Level?
    }

    let id: String
    let name: String
    let vendor: String
    let lang: Lang
    let isStale: Bool
    let isDisabled: Bool
    let level: CheckState.Level?
    let running: Bool
    let isNew: Bool
    let pills: [Pill]
    let isFavorite: Bool
    let isKnownToFL: Bool
    let category: String?
    let size: Int64
    let color: LabelColor?
    let isExpanded: Bool
    let usesFL: Bool
    let favoritesBusy: Bool
    let pictureURL: URL?
    let pictureHasHeader: Bool
    let picturesBusy: Bool
    /// What the row's buttons act on.
    let entries: [String]
    let favorites: [String]
}

/// Why the list has nothing to show.
enum EmptyList: Equatable {
    case noMatches, noPlugins

    init(query: String, filter: CatalogFilter, plugins: Int) {
        self = !query.isEmpty || filter != .all || plugins > 0 ? .noMatches : .noPlugins
    }
}
