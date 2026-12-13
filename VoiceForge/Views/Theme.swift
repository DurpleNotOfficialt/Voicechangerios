import SwiftUI

enum AppTheme {
    static let backgroundTop = Color(red: 0.055, green: 0.055, blue: 0.095)
    static let backgroundBottom = Color(red: 0.015, green: 0.015, blue: 0.035)
    static let accent = Color(red: 0.62, green: 0.42, blue: 1.00)
    static let accentSecondary = Color(red: 0.20, green: 0.95, blue: 0.85)
    static let record = Color(red: 1.00, green: 0.23, blue: 0.36)
    static let cardFill = Color.white.opacity(0.055)
    static let cardStroke = Color.white.opacity(0.09)
}

struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [AppTheme.backgroundTop, AppTheme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [AppTheme.accent.opacity(0.22), Color.clear],
                center: .topLeading,
                startRadius: 10,
                endRadius: 520
            )
            RadialGradient(
                colors: [AppTheme.accentSecondary.opacity(0.10), Color.clear],
                center: .bottomTrailing,
                startRadius: 10,
                endRadius: 480
            )
        }
        .ignoresSafeArea()
    }
}

struct GlassCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(AppTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(AppTheme.cardStroke, lineWidth: 1)
            )
    }
}
