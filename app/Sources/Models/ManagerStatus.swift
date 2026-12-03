import Foundation

enum ManagerStatus: Equatable {
    case idle
    case checked(ok: Int, warnings: Int, failed: Int)
    case trashed(Int)
    /// A job that went through in part: how much, and what stayed.
    case partly(done: Int, failed: [String])
    /// The list was saved to a file: how many plugins it has.
    case exported(Int)
    /// Plugins turned off (`disabled`) or on again.
    case toggled(disabled: Bool, count: Int)
    case fixed
    /// The star of a plugin FL has not scanned yet.
    case notSeenByFL
    case cancelled
    case failed(String)
}

/// How far the background check has got.
struct CheckProgress: Equatable {
    let done: Int
    let total: Int
    let current: String
}
