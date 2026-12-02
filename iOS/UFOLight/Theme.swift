import SwiftUI
import UIKit

extension RGBColor {
    var displayColor: Color {
        Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: 1)
    }

    init?(displayColor: Color) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(displayColor).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(1, max(0, value)) * 255).rounded()) }
        self.init(r: byte(red), g: byte(green), b: byte(blue))
    }
}

enum OrbitTheme {
    static let background = Color(red: 16/255, green: 18/255, blue: 15/255)
    static let panel = Color(red: 25/255, green: 28/255, blue: 24/255)
    static let line = Color(red: 48/255, green: 53/255, blue: 44/255)
    static let muted = Color(red: 157/255, green: 166/255, blue: 149/255)
    static let lime = Color(red: 215/255, green: 248/255, blue: 138/255)
}

struct ControlCard<Content: View>: View {
    let title: String
    let label: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(label).font(.caption2.monospaced()).foregroundStyle(OrbitTheme.muted)
            }
            content
        }
        .padding(22)
        .background(OrbitTheme.panel, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(OrbitTheme.line))
    }
}

struct ChoiceButton<Label: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, 4)
                .background(selected ? OrbitTheme.lime : Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(selected ? OrbitTheme.background : .white)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? OrbitTheme.lime : OrbitTheme.line))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
