import SwiftUI

enum CutieTheme {
    static let background = LinearGradient(
        colors: [
            Color(red: 0.06, green: 0.05, blue: 0.12),
            Color(red: 0.09, green: 0.06, blue: 0.18),
            Color(red: 0.05, green: 0.05, blue: 0.10)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let accentGradient = LinearGradient(
        colors: [
            Color(red: 0.58, green: 0.34, blue: 0.98),
            Color(red: 0.92, green: 0.28, blue: 0.62)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let cardFill = Color.white.opacity(0.065)
    static let cardBorder = Color.white.opacity(0.11)
    static let secondaryText = Color.white.opacity(0.65)
}

struct GlassCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(CutieTheme.cardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(CutieTheme.cardBorder, lineWidth: 1)
                    )
            )
    }
}

struct BadgePill: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.18))
        .foregroundColor(color)
        .clipShape(Capsule())
    }
}

struct EmptyStateCard: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        GlassCard {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 42))
                    .foregroundStyle(CutieTheme.accentGradient)
                Text(title)
                    .font(.headline)
                    .foregroundColor(.white)
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(CutieTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }
}

struct LiveWaveformMeter: View {
    let power: Float
    let isActive: Bool

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<14, id: \.self) { index in
                let factor = abs(sin(Double(index) * 0.7 + Double(power) * 5.0))
                let height = isActive ? max(6, CGFloat(power) * 34 * CGFloat(0.4 + 0.6 * factor)) : 6
                Capsule()
                    .fill(CutieTheme.accentGradient)
                    .frame(width: 4, height: height)
                    .animation(.easeOut(duration: 0.1), value: power)
            }
        }
        .frame(height: 36)
    }
}
