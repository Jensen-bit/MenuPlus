import AppKit
import SwiftUI

struct ClipRow: View {
    let item: ClipItem
    let index: Int
    let selected: Bool
    let theme: Theme
    let onPick: () -> Void
    @EnvironmentObject var store: ClipboardStore

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let image = store.image(for: item) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(previewText)
                    .font(.system(size: 12, design: looksLikeCode ? .monospaced : .default))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    if index < 9 {
                        Text("⌘\(index + 1)").font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(theme.cardStrong))
                    }
                    Text(meta).font(.system(size: 10)).foregroundColor(theme.muted).lineLimit(1)
                }
            }
            VStack(spacing: 6) {
                Button { store.togglePin(item) } label: {
                    Image(systemName: item.pinned ? "pin.fill" : "pin")
                        .foregroundColor(item.pinned ? theme.accent : theme.muted)
                }
                .buttonStyle(.plain)
                .help(item.pinned ? "Unpin" : "Pin so it is never cleared")
                Button { store.delete(item) } label: {
                    Image(systemName: "xmark").foregroundColor(theme.muted)
                }
                .buttonStyle(.plain)
                .help("Delete")
            }
            .font(.system(size: 11))
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? theme.accent.opacity(0.28) : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: onPick)
        .contextMenu {
            Button("Copy") { store.copy(item) }
            Button(item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
            Button("Delete") { store.delete(item) }
        }
    }

    private var previewText: String {
        if item.isImage { return "Image" }
        let text = item.text ?? ""
        let collapsed = text.split(whereSeparator: \.isNewline).prefix(3).joined(separator: "\n")
        return String(collapsed.prefix(300))
    }

    private var looksLikeCode: Bool {
        guard let text = item.text else { return false }
        return text.contains("{") || text.contains("();") || text.hasPrefix("$ ") || text.hasPrefix("git ") || text.hasPrefix("brew ")
    }

    private var meta: String {
        var parts = [relativeTime(item.date)]
        if let source = item.source { parts.append(source) }
        if let text = item.text, text.count > 300 { parts.append("\(text.count) characters") }
        return parts.joined(separator: " · ")
    }
}

/// Clipboard tab inside the menu bar window.
struct ClipboardMenuView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: ClipboardStore
    @State private var query = ""
    @State private var pinnedOnly = false
    @State private var confirmClear = false

    var body: some View {
        let theme = settings.theme
        let items = store.filtered(query, pinnedOnly: pinnedOnly)
        VStack(spacing: 10) {
            SearchField(placeholder: "Search clipboard", text: $query, theme: theme)
            HStack {
                PillPicker(options: [(false, "All"), (true, "Pinned")], selection: $pinnedOnly, theme: theme)
                    .frame(width: 150)
                Spacer()
                SubtleButton(title: store.paused ? "Resume" : "Pause", systemImage: store.paused ? "play.fill" : "pause.fill", theme: theme) {
                    store.paused.toggle()
                }
                SubtleButton(title: confirmClear ? "Sure?" : "Clear", systemImage: "trash", theme: theme) {
                    if confirmClear { store.clearUnpinned(); confirmClear = false } else { confirmClear = true }
                }
            }
            VStack(spacing: 2) {
                if items.isEmpty {
                    Text(store.items.isEmpty ? "Copy something and it shows up here." : "Nothing matches.")
                        .font(.system(size: 12)).foregroundColor(theme.muted).padding(16)
                }
                ForEach(Array(items.prefix(150).enumerated()), id: \.element.id) { index, item in
                    ClipRow(item: item, index: index, selected: false, theme: theme) {
                        store.paste(item, into: FrontApp.shared.lastOther)
                    }
                }
            }
            .card(theme, padding: 6)
            Text(settings.pasteDirectly ? "Click an item to paste it into the app you were using. ⌘⇧V opens this list anywhere."
                                        : "Click an item to copy it. ⌘⇧V opens this list anywhere.")
                .font(.system(size: 10)).foregroundColor(theme.muted)
        }
    }
}

/// The floating panel opened with ⌘⇧V.
struct ClipboardPanelView: View {
    @ObservedObject var state: ClipPanelState
    let onPick: (ClipItem) -> Void
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: ClipboardStore
    @FocusState private var searchFocused: Bool

    var body: some View {
        let theme = settings.theme
        let items = store.filtered(state.query, pinnedOnly: state.pinnedOnly)
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(theme.muted)
                TextField("Search clipboard", text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($searchFocused)
                Toggle(isOn: $state.pinnedOnly) { Image(systemName: "pin") }
                    .toggleStyle(.button)
                    .help("Pinned only")
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Capsule().fill(theme.card))
            .padding(.top, 14)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 2) {
                        if items.isEmpty {
                            Text("Nothing here yet.").font(.system(size: 12)).foregroundColor(theme.muted).padding(20)
                        }
                        ForEach(Array(items.prefix(150).enumerated()), id: \.element.id) { index, item in
                            ClipRow(item: item, index: index, selected: index == state.selection, theme: theme) { onPick(item) }
                                .id(index)
                        }
                    }
                }
                .onChange(of: state.selection) { value in
                    withAnimation(.easeOut(duration: 0.1)) { proxy.scrollTo(value, anchor: .center) }
                }
            }
            Text("↑↓ choose · ↩ paste · ⌘1–9 quick paste · esc close")
                .font(.system(size: 10)).foregroundColor(theme.muted)
                .padding(.bottom, 10)
        }
        .padding(.horizontal, 12)
        .frame(width: 380, height: 480)
        .background(ThemeBackground(settings: settings))
        .foregroundColor(theme.text)
        .environment(\.colorScheme, theme.isDark ? .dark : .light)
        .onChange(of: state.focusToken) { _ in searchFocused = true }
        .onChange(of: state.query) { _ in state.selection = 0 }
        .onAppear { searchFocused = true }
    }
}
