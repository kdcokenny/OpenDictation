import SwiftUI

enum Look {
    static let blue = Color(red: 52 / 255, green: 120 / 255, blue: 246 / 255)
    static let link = Color(red: 91 / 255, green: 155 / 255, blue: 248 / 255)
    static let currentNumber = Color(red: 72 / 255, green: 149 / 255, blue: 248 / 255)
    static let pageBackground = shade(dark: 39 / 255, light: 246 / 255)
    static let ink = shade(dark: 1, light: 0)
    static let surface = shade(dark: 1, light: 1)

    static func ink(_ opacity: Double) -> Color { ink.opacity(opacity) }

    private static func shade(dark: Double, light: Double) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(white: isDark ? dark : light, alpha: 1)
        })
    }
}

struct CapsuleButtonStyle: ButtonStyle {
    enum Kind { case next, waiting, disabled }

    let kind: Kind
    var height: Double = 24
    var padding: Double = 12

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(kind == .next ? .white : Look.ink(kind == .disabled ? 0.3 : 1))
            .padding(.horizontal, padding)
            .frame(height: height)
            .background(fill, in: .capsule)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .contentShape(.capsule)
    }

    private var fill: Color {
        switch kind {
        case .next: Look.blue
        case .waiting: Look.ink(0.21)
        case .disabled: Look.ink(0.037)
        }
    }
}

struct BackButton: View {
    let fill: Double
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 13))
                .foregroundStyle(Look.ink)
                .frame(width: 28, height: 28)
                .background(Look.ink(fill), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
    }
}
