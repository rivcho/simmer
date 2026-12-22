import SwiftUI

extension Color {
    /// Brand green, matching the app icon. Used instead of the system accent (blue).
    static let brand = Color(red: 0.16, green: 0.72, blue: 0.47)
}

/// A soft rounded module, like Control Center tiles.
struct Card<Content: View>: View {
    var spacing: CGFloat = 12
    var verticalPadding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(.horizontal, 14)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Neutral, flat pill button with a hover state.
struct PillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.vertical, 7)
            // Pills stretch to fill the row anyway; small side padding keeps "Discharge" on one line next to the ✕.
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .background(
                .primary.opacity(configuration.isPressed ? 0.14 : hovering && isEnabled ? 0.1 : 0.06),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .foregroundStyle(.primary)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// Borderless icon button for footers.
struct IconButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .regular))
            .frame(width: 28, height: 28)
            .background(.primary.opacity(configuration.isPressed ? 0.12 : hovering ? 0.07 : 0), in: Circle())
            .foregroundStyle(.secondary)
            .contentShape(Circle())
            .onHover { hovering = $0 }
    }
}

/// Battery level bar with a marker at the charge limit.
struct ChargeBar: View {
    let percent: Int
    let limit: Int?
    let color: Color

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.07))
                Capsule()
                    .fill(color.opacity(0.85))
                    .frame(width: max(6, w * CGFloat(percent) / 100))
                if let limit {
                    Capsule()
                        .fill(.primary.opacity(0.45))
                        .frame(width: 2, height: 10)
                        .offset(x: w * CGFloat(limit) / 100 - 1)
                        .help("Limit \(limit)%")
                }
            }
        }
        .frame(height: 6)
        .animation(.easeInOut(duration: 0.3), value: percent)
    }
}
