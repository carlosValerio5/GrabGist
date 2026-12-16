import AppKit
import SwiftUI

/// GrabGist's look: near-black neutrals, hairline borders, compact type, one accent.
/// Shared with the author's other programs (Cursor-like dark).
enum Theme {
    static let background = Color(hex: 0x0B0B0C)
    static let raised = Color(hex: 0x0F0F11)
    static let surface = Color(hex: 0x121214)
    static let surface2 = Color(hex: 0x17171A)
    static let hover = Color(hex: 0x1C1C20)
    static let line = Color(hex: 0x1F1F23)
    static let lineStrong = Color(hex: 0x2A2A30)
    static let text = Color(hex: 0xEDEDEF)
    static let text2 = Color(hex: 0xB4B4BC)
    static let muted = Color(hex: 0x8A8A93)
    static let faint = Color(hex: 0x55555D)
    static let accent = Color(hex: 0x3DD68C)
    static let accentDim = Color(hex: 0x3DD68C, opacity: 0.12)
    static let cloud = Color(hex: 0xE8B24A)
    static let cloudDim = Color(hex: 0xE8B24A, opacity: 0.12)
    static let danger = Color(hex: 0xF0616D)

    static let radius: CGFloat = 8
    static let body = Font.system(size: 13)
    static let small = Font.system(size: 12)
    static let caption = Font.system(size: 11)
    static let mono = Font.system(size: 12.5, design: .monospaced)

    static let nsBackground = NSColor(Theme.background)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

// MARK: - Components

/// A key chip, like ⌃⇧1.
struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.text2)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 18)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong))
    }
}

/// A small label chip; green for on-device, amber for cloud.
struct Tag: View {
    let text: String
    var systemImage: String?
    var color: Color = Theme.muted

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).font(.system(size: 9, weight: .semibold)) }
            Text(text)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(color.opacity(0.12), in: Capsule())
    }
}

/// Small uppercase heading over a group of rows.
struct SectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 2)
    }
}

/// A bordered group of rows separated by hairlines.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.offset) { index, subview in
                    if index > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                    subview
                }
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
    }
}

/// Label and description on the left, control on the right.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.body).foregroundStyle(Theme.text)
                if let detail {
                    Text(detail).font(Theme.small).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

/// Flat button: filled accent for the main action, quiet outline otherwise.
struct ThemedButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(prominent ? Color.black : Theme.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(prominent ? Theme.accent : (configuration.isPressed ? Theme.hover : Theme.surface2))
            )
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(prominent ? Color.clear : Theme.lineStrong))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == ThemedButtonStyle {
    static var themed: ThemedButtonStyle { ThemedButtonStyle() }
    static var themedProminent: ThemedButtonStyle { ThemedButtonStyle(prominent: true) }
}

/// A full-width row that highlights on hover, for lists and menus.
struct HoverRow<Content: View>: View {
    var action: () -> Void
    @ViewBuilder var content: Content
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            content
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(hovering ? Theme.hover : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// A pop-up menu that looks like the theme's fields.
struct ThemedMenu<Items: View>: View {
    let title: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: 8) {
                Text(title).font(Theme.small).foregroundStyle(Theme.text)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .frame(width: 220)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.lineStrong))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// Text field with the theme's surface and border.
struct ThemedTextField: View {
    let placeholder: String
    @Binding var text: String
    var width: CGFloat = 220

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.faint))
            .textFieldStyle(.plain)
            .font(Theme.small)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(width: width)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.lineStrong))
    }
}

/// A colored dot for status lines.
struct StatusDot: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 6, height: 6)
            .shadow(color: color.opacity(0.6), radius: 3)
    }
}
