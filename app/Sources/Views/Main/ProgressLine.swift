import SwiftUI
import AppKit

/// A job's progress under the filters. It watches only the job's steps, so the window isn't drawn
/// again for each of them.
struct ProgressLine<Accessory: View>: View {
    @ObservedObject var live: LiveProgress
    let label: (CheckProgress) -> String
    let accessory: Accessory

    init(live: LiveProgress, label: @escaping (CheckProgress) -> String, @ViewBuilder accessory: () -> Accessory) {
        self.live = live
        self.label = label
        self.accessory = accessory()
    }

    var body: some View {
        if let progress = live.step {
            VStack(spacing: 6) {
                HStack {
                    Text(label(progress))
                        .font(.system(size: 12))
                        .foregroundColor(.label)
                        .lineLimit(1)
                    Spacer()
                    accessory
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.inset)
                        Capsule()
                            .fill(accentGradient)
                            .frame(width: max(4, geo.size.width * CGFloat(progress.done) / CGFloat(max(progress.total, 1))))
                    }
                }
                .frame(height: 3)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }
}
