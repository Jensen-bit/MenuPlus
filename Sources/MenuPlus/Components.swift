import AppKit
import SwiftUI

struct CardBackground: ViewModifier {
    let theme: Theme
    var padding: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(theme.stroke, lineWidth: 1))
    }
}

extension View {
    func card(_ theme: Theme, padding: CGFloat = 12) -> some View {
        modifier(CardBackground(theme: theme, padding: padding))
    }
}

struct Ring: View {
    let value: Double
    let color: Color
    let track: Color
    var lineWidth: CGFloat = 9

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(value, 0.004), 1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.45), value: value)
        }
    }
}

struct BarHistory: View {
    let values: [Double]
    let color: Color
    var maxValue: Double? = nil
    var slots = SystemMonitor.historyLength

    var body: some View {
        Canvas { context, size in
            let top = maxValue ?? max(values.max() ?? 1, 0.0001)
            let width = size.width / CGFloat(max(slots, 1))
            let shown = Array(values.suffix(slots))
            let offset = slots - shown.count
            for (index, value) in shown.enumerated() {
                let fraction = CGFloat(min(max(value / max(top, 0.0001), 0), 1))
                let height = max(fraction * size.height, 1.5)
                let rect = CGRect(x: CGFloat(index + offset) * width + width * 0.14,
                                  y: size.height - height, width: width * 0.72, height: height)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: min(width * 0.3, 2)),
                    with: .linearGradient(Gradient(colors: [color, color.opacity(0.5)]),
                                          startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                          endPoint: CGPoint(x: rect.midX, y: rect.maxY))
                )
            }
        }
    }
}

struct PillPicker<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    let theme: Theme
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let selected = selection == option.0
                Button {
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.08) : .spring(response: 0.22, dampingFraction: 0.9)) {
                        selection = option.0
                    }
                } label: {
                    Text(option.1)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background {
                            if selected {
                                Capsule().fill(theme.accent).matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .foregroundColor(selected ? .white : theme.text)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(theme.card))
        .overlay(Capsule().stroke(theme.stroke, lineWidth: 1))
    }
}

struct ToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool
    let theme: Theme

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundColor(theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(theme.accent)
        }
        .padding(.vertical, 6)
    }
}

struct StatLine: View {
    let label: String
    let value: String
    let theme: Theme
    var dot: Color? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
            Text(label).foregroundColor(theme.muted)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.system(size: 12))
    }
}

struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    let theme: Theme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(theme.muted)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(theme.muted) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Capsule().fill(theme.card))
        .overlay(Capsule().stroke(theme.stroke, lineWidth: 1))
    }
}

struct AccentButton: View {
    let title: String
    var systemImage: String? = nil
    let theme: Theme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Capsule().fill(theme.accent))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct SubtleButton: View {
    let title: String
    var systemImage: String? = nil
    let theme: Theme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(theme.cardStrong))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct AccessibilityBanner: View {
    let theme: Theme
    let reason: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hand.raised.fill").foregroundColor(theme.disk)
            VStack(alignment: .leading, spacing: 6) {
                Text("Accessibility access needed").font(.system(size: 12, weight: .semibold))
                Text(reason).font(.system(size: 11)).foregroundColor(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                SubtleButton(title: "Open Accessibility settings", theme: theme) {
                    Access.prompt()
                    Access.openSettings()
                }
            }
        }
        .card(theme)
    }
}

func relativeTime(_ date: Date) -> String {
    let seconds = Int(-date.timeIntervalSinceNow)
    if seconds < 60 { return "now" }
    if seconds < 3600 { return "\(seconds / 60)m" }
    if seconds < 86400 { return "\(seconds / 3600)h" }
    return "\(seconds / 86400)d"
}
