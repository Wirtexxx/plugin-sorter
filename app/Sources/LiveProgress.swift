import Foundation

/// Step-by-step progress of a long job. Watched only by the lines that show it: the window isn't
/// drawn again for every step.
final class LiveProgress: ObservableObject {
    @Published var step: CheckProgress?
    @Published var fraction: Double = 0
}
