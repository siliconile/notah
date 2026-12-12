import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum NotahTheme {
    // Obsidian glass chrome (header, search, folders, vault shell)
    static let chromeFill = Color(red: 0.09, green: 0.10, blue: 0.12).opacity(0.84)
    static let chromeSurface = Color.white.opacity(0.08)
    static let chromeSurfaceHover = Color.white.opacity(0.14)
    static let chromeBorder = Color.white.opacity(0.15)
    static let chromeInk = Color(red: 0.96, green: 0.95, blue: 0.93)
    static let chromeMuted = Color(red: 0.68, green: 0.69, blue: 0.72)

    // Warm crafted amber accent
    static let accent = Color(red: 0.85, green: 0.60, blue: 0.24)
    static let cardAccent = Color(red: 0.14, green: 0.38, blue: 0.68)

    // Paper card ink
    static let ink = Color(red: 0.11, green: 0.12, blue: 0.14)
    static let muted = Color(red: 0.36, green: 0.37, blue: 0.41)

    static func cardFill(_ tint: NoteRecord.Tint) -> Color {
        switch tint {
        case .neutral: return Color(red: 0.98, green: 0.972, blue: 0.956)
        case .amber: return Color(red: 0.968, green: 0.910, blue: 0.643)
        case .fern: return Color(red: 0.831, green: 0.910, blue: 0.831)
        case .sky: return Color(red: 0.831, green: 0.898, blue: 0.961)
        case .rose: return Color(red: 0.965, green: 0.843, blue: 0.863)
        case .lilac: return Color(red: 0.886, green: 0.855, blue: 0.969)
        }
    }

    static func dotColor(_ tint: NoteRecord.Tint) -> Color {
        switch tint {
        case .neutral: return Color(red: 0.94, green: 0.93, blue: 0.90)
        case .amber: return Color(red: 0.93, green: 0.79, blue: 0.32)
        case .fern: return Color(red: 0.47, green: 0.74, blue: 0.49)
        case .sky: return Color(red: 0.41, green: 0.69, blue: 0.92)
        case .rose: return Color(red: 0.91, green: 0.51, blue: 0.58)
        case .lilac: return Color(red: 0.67, green: 0.56, blue: 0.92)
        }
    }
}

private struct PointerCursorModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.onHover { hovering in
            if hovering {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
    }
}

extension View {
    func pointingHandCursor() -> some View {
        modifier(PointerCursorModifier())
    }
}

struct ChromeIconButton: View {
    var symbol: String
    var label: String
    var active = false
    var size: CGFloat = 29
    var action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(active ? NotahTheme.accent : NotahTheme.chromeInk.opacity(hovered ? 1.0 : 0.86))
                .frame(width: size, height: size)
                .background(
                    Circle().fill(
                        active ? NotahTheme.accent.opacity(0.20)
                               : (hovered ? NotahTheme.chromeSurfaceHover : NotahTheme.chromeSurface)
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering in
            hovered = isHovering
            if isHovering { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct IconButton: View {
    var symbol: String
    var label: String
    var active = false
    var lightChrome = false
    var action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(
                    active ? (lightChrome ? NotahTheme.cardAccent : NotahTheme.accent)
                           : (lightChrome ? NotahTheme.ink.opacity(hovered ? 0.9 : 0.58) : NotahTheme.chromeMuted)
                )
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            active ? (lightChrome ? NotahTheme.cardAccent.opacity(0.14) : NotahTheme.accent.opacity(0.18))
                                   : (hovered ? (lightChrome ? Color.black.opacity(0.07) : NotahTheme.chromeSurfaceHover) : .clear)
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering in
            hovered = isHovering
            if isHovering { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct LeftEdgeResizeHandle: NSViewRepresentable {
    var onDragDelta: (CGFloat) -> Void
    var onResizeStateChange: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> ResizeGripNSView {
        let view = ResizeGripNSView()
        view.onDragDelta = onDragDelta
        view.onResizeStateChange = onResizeStateChange
        return view
    }

    func updateNSView(_ nsView: ResizeGripNSView, context: Context) {
        nsView.onDragDelta = onDragDelta
        nsView.onResizeStateChange = onResizeStateChange
    }

    final class ResizeGripNSView: NSView {
        var onDragDelta: ((CGFloat) -> Void)?
        var onResizeStateChange: ((Bool) -> Void)?
        private var lastMouseX: CGFloat = 0
        private var tracking: NSTrackingArea?
        private var hovering = false { didSet { needsDisplay = true } }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            tracking = area
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func mouseEntered(with event: NSEvent) {
            hovering = true
            NSCursor.resizeLeftRight.set()
        }

        override func mouseExited(with event: NSEvent) {
            hovering = false
            NSCursor.arrow.set()
        }

        override func mouseDown(with event: NSEvent) {
            onResizeStateChange?(true)
            lastMouseX = NSEvent.mouseLocation.x
        }

        override func mouseDragged(with event: NSEvent) {
            let currentX = NSEvent.mouseLocation.x
            let delta = lastMouseX - currentX
            lastMouseX = currentX
            if abs(delta) > 0.2 {
                onDragDelta?(delta)
            }
        }

        override func mouseUp(with event: NSEvent) {
            onResizeStateChange?(false)
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            // Keep alpha > 0 across the full resize strip so clicks never pass through to windows behind.
            NSColor.black.withAlphaComponent(0.01).setFill()
            bounds.fill()

            guard hovering else { return }
            let pill = NSRect(x: 3, y: bounds.midY - 28, width: 4, height: 56)
            let path = NSBezierPath(roundedRect: pill, xRadius: 2, yRadius: 2)
            NSColor(srgbRed: 0.22, green: 0.24, blue: 0.27, alpha: 0.90).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.32).setStroke()
            path.lineWidth = 0.8
            path.stroke()
        }
    }
}

struct WorkspaceView: View {
    @ObservedObject var notes: NotesStore
    @ObservedObject var vault: VaultStore
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var launchAtLogin = LaunchAtLogin.shared
    var close: () -> Void
    var onResizeWidth: (CGFloat) -> Void = { _ in }
    var onResizeStateChange: (Bool) -> Void = { _ in }

    private enum PanelPage {
        case notes, folders, vault
    }

    @State private var page: PanelPage = .notes
    @State private var showSearch = false
    @State private var query = ""
    @State private var resolvedQuery = ""
    @State private var namePrompt: NamePrompt?
    @State private var pendingDeletion: NoteRecord?
    @FocusState private var searchFocused: Bool

    private struct NamePrompt: Identifiable {
        var id = UUID()
        var record: NoteRecord?
    }

    var body: some View {
        // Keep the resize grip physically on the left edge of the right-docked panel regardless of RTL.
        HStack(spacing: 0) {
            LeftEdgeResizeHandle(onDragDelta: onResizeWidth, onResizeStateChange: onResizeStateChange)
                .frame(width: 10)
                .frame(maxHeight: .infinity)

            VStack(spacing: 10) {
                headerPill
                if showSearch && page == .notes {
                    searchPill
                }
                if let status = notes.status, page != .vault {
                    statusBanner(status)
                }

                switch page {
                case .notes:
                    notesStack
                case .folders:
                    foldersStack
                case .vault:
                    VaultView(store: vault)
                }
            }
            .environment(\.layoutDirection, l10n.layoutDirection)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .padding(.trailing, 10)
            .padding(.leading, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.layoutDirection, .leftToRight)
        .background(Color.clear)
        .task(id: query) {
            if query.isEmpty {
                resolvedQuery = ""
                return
            }
            do { try await Task.sleep(nanoseconds: 160_000_000) } catch { return }
            resolvedQuery = query
        }
        .onReceive(NotificationCenter.default.publisher(for: .notahNewNote)) { _ in addNote() }
        .onReceive(NotificationCenter.default.publisher(for: .notahFind)) { _ in
            openNotesPage()
            showSearch = true
            DispatchQueue.main.async { searchFocused = true }
        }
        .sheet(item: $namePrompt) { prompt in
            NameSheet(
                title: prompt.record == nil ? l10n.newFolder : l10n.renameFolder,
                name: prompt.record?.title ?? ""
            ) { name in
                if let record = prompt.record { notes.update(record.id) { $0.title = name } }
                else {
                    notes.addFolder(title: name)
                    page = .notes
                }
            }
            .environment(\.layoutDirection, l10n.layoutDirection)
        }
        .confirmationDialog(
            l10n.deleteConfirm(pendingDeletion?.displayTitle ?? ""),
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible
        ) {
            Button(l10n.delete, role: .destructive) {
                if let record = pendingDeletion { notes.delete(record) }
                pendingDeletion = nil
            }
            Button(l10n.cancel, role: .cancel) { pendingDeletion = nil }
        } message: {
            if pendingDeletion?.kind == .folder { Text(l10n.folderDeleteMessage) }
        }
    }

    private var currentTitle: String {
        switch page {
        case .folders: return l10n.folders
        case .vault: return l10n.vault
        case .notes:
            switch notes.scope {
            case .all: return l10n.allNotes
            case .inbox: return l10n.inbox
            case .folder(let id): return notes.folderName(for: id)
            }
        }
    }

    private var headerPill: some View {
        HStack(spacing: 8) {
            ChromeIconButton(
                symbol: l10n.isArabic ? "chevron.right" : "chevron.left",
                label: page == .notes ? l10n.foldersAndVault : l10n.backToNotes
            ) {
                withAnimation(.easeOut(duration: 0.16)) {
                    if page == .notes { page = .folders }
                    else { openNotesPage() }
                }
            }

            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    if page == .notes { page = .folders }
                    else { openNotesPage() }
                }
            } label: {
                Text(currentTitle)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(NotahTheme.chromeInk)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()

            if page == .notes {
                ChromeIconButton(symbol: "magnifyingglass", label: l10n.searchNotes, active: showSearch) {
                    withAnimation(.easeOut(duration: 0.15)) {
                        showSearch.toggle()
                        if showSearch {
                            DispatchQueue.main.async { searchFocused = true }
                        } else {
                            query = ""
                            resolvedQuery = ""
                        }
                    }
                }
                ChromeIconButton(symbol: "plus", label: l10n.newNote) { addNote() }
                    .onDrop(of: [.plainText, .url], isTargeted: nil, perform: dropText)
            } else if page == .folders {
                ChromeIconButton(symbol: "folder.badge.plus", label: l10n.newFolder) {
                    namePrompt = NamePrompt()
                }
            }

            ChromeIconButton(symbol: page == .vault ? "lock.fill" : "lock", label: l10n.vault, active: page == .vault) {
                withAnimation(.easeOut(duration: 0.16)) {
                    if page == .vault {
                        openNotesPage()
                    } else {
                        page = .vault
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(NotahTheme.chromeFill)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(NotahTheme.chromeBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 14, x: 0, y: 6)
        .environment(\.colorScheme, .dark)
    }

    private var searchPill: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(NotahTheme.chromeMuted)
            TextField(l10n.searchNotes, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(NotahTheme.chromeInk)
                .focused($searchFocused)
                .accessibilityLabel(l10n.searchNotes)
            if !query.isEmpty {
                Button {
                    query = ""
                    resolvedQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(NotahTheme.chromeMuted)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .accessibilityLabel(l10n.clearSearch)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NotahTheme.chromeFill)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(NotahTheme.chromeBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 3)
        .environment(\.colorScheme, .dark)
    }

    private func statusBanner(_ status: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(NotahTheme.accent)
            Text(status)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(NotahTheme.chromeInk)
                .lineLimit(2)
            Spacer(minLength: 0)
            IconButton(symbol: "xmark", label: l10n.dismiss) { notes.status = nil }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(NotahTheme.chromeFill)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
        .environment(\.colorScheme, .dark)
    }

    private var notesStack: some View {
        let visible = notes.visibleNotes(query: resolvedQuery)
        return Group {
            if visible.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: resolvedQuery.isEmpty ? "note.text" : "magnifyingglass")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(NotahTheme.accent)
                    Text(resolvedQuery.isEmpty ? l10n.noNotesYet : l10n.noMatchingNotes)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(NotahTheme.chromeInk)
                    if resolvedQuery.isEmpty {
                        Text(l10n.dropTextHint)
                            .font(.system(size: 12))
                            .foregroundStyle(NotahTheme.chromeMuted)
                            .multilineTextAlignment(.center)
                        Button(action: addNote) {
                            Label(l10n.newNote, systemImage: "plus")
                                .font(.system(size: 12.5, weight: .semibold))
                                .padding(.horizontal, 15)
                                .padding(.vertical, 8)
                                .foregroundStyle(NotahTheme.ink)
                                .background(NotahTheme.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .padding(.top, 4)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(NotahTheme.chromeFill)
                    }
                )
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
                .shadow(color: .black.opacity(0.24), radius: 12, x: 0, y: 5)
                .onDrop(of: [.plainText, .url], isTargeted: nil, perform: dropText)
                .environment(\.colorScheme, .dark)
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { close() }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 10) {
                            ForEach(visible) { record in
                                NoteCardView(
                                    notes: notes,
                                    record: record,
                                    isSelected: notes.selected == record.id,
                                    onSelect: { notes.selected = record.id },
                                    onDelete: { pendingDeletion = record }
                                )
                                .id(record.id)
                                .onDrag { provider(record.id) }
                                .onDrop(of: [noteDrag], isTargeted: nil) {
                                    dropRecord($0) { notes.reorder($0, before: record.id) }
                                }
                                .contextMenu { noteActions(record) }
                            }
                        }
                        .padding(.bottom, 20)
                    }
                    .onChange(of: notes.selected) { id in
                        if let id {
                            withAnimation(.easeOut(duration: 0.18)) {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                    }
                    .onDrop(of: [.plainText, .url], isTargeted: nil, perform: dropText)
                }
            }
        }
    }

    private var foldersStack: some View {
        VStack(spacing: 10) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    VStack(spacing: 4) {
                        folderCardRow(l10n.allNotes, symbol: "rectangle.stack", count: notes.notes.count, scope: .all)
                        folderCardRow(l10n.inbox, symbol: "tray", count: inboxCount, scope: .inbox)
                            .onDrop(of: [noteDrag], isTargeted: nil) { dropRecord($0) { notes.move($0, to: nil) } }
                    }
                    .padding(8)
                    .background(chromeCardBackground(radius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
                    .shadow(color: .black.opacity(0.24), radius: 10, x: 0, y: 4)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(l10n.folders)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(NotahTheme.chromeMuted)
                            Spacer()
                            Button {
                                namePrompt = NamePrompt()
                            } label: {
                                Label(l10n.newLabel, systemImage: "plus")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(NotahTheme.accent)
                            }
                            .buttonStyle(.plain)
                            .pointingHandCursor()
                        }
                        .padding(.horizontal, 8)
                        .padding(.top, 4)

                        if notes.folders.isEmpty {
                            Text(l10n.noFoldersYet)
                                .font(.system(size: 12))
                                .foregroundStyle(NotahTheme.chromeMuted)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                        } else {
                            ForEach(notes.folders) { folder in
                                folderCardRow(
                                    folder.displayTitle,
                                    symbol: folder.pinned ? "pin.fill" : "folder.fill",
                                    count: notes.notes.filter { $0.folder == folder.id }.count,
                                    scope: .folder(folder.id)
                                )
                                .onDrag { provider(folder.id) }
                                .onDrop(of: [noteDrag], isTargeted: nil) { items in
                                    dropRecord(items) { id in
                                        if notes.records[id]?.kind == .folder { notes.reorder(id, before: folder.id) }
                                        else { notes.move(id, to: folder.id) }
                                    }
                                }
                                .contextMenu {
                                    Button(folder.pinned ? l10n.unpinFolder : l10n.pinFolder) {
                                        notes.update(folder.id) { $0.pinned.toggle() }
                                    }
                                    Button(l10n.renameFolder) { namePrompt = NamePrompt(record: folder) }
                                    Divider()
                                    Button(l10n.deleteFolder, role: .destructive) { pendingDeletion = folder }
                                }
                            }
                        }
                    }
                    .padding(8)
                    .background(chromeCardBackground(radius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
                    .shadow(color: .black.opacity(0.24), radius: 10, x: 0, y: 4)
                }
                .padding(.bottom, 6)
            }

            settingsDock
        }
        .environment(\.colorScheme, .dark)
        .onAppear { launchAtLogin.refresh() }
    }

    private var settingsDock: some View {
        let syncLabel = notes.libraryName == "On this Mac" ? l10n.onThisMac : notes.libraryName
        return HStack(spacing: 14) {
            dockButton(
                symbol: vault.contents == nil ? "lock.shield.fill" : "lock.open.fill",
                active: vault.contents != nil,
                tooltip: "\(l10n.encryptedVault) (\(vault.contents == nil ? l10n.vaultLockedSubtitle : l10n.vaultUnlockedSubtitle))"
            ) {
                withAnimation(.easeOut(duration: 0.16)) { page = .vault }
            }

            dockButton(
                symbol: "arrow.triangle.2.circlepath.icloud.fill",
                active: notes.libraryName != "On this Mac",
                tooltip: "\(l10n.icloudSync): \(syncLabel)"
            ) {
                notes.chooseLibrary()
            }

            dockButton(
                symbol: "power",
                active: launchAtLogin.isEnabled,
                tooltip: "\(l10n.launchAtLoginTitle): \(launchAtLogin.isEnabled ? l10n.launchAtLoginOn : l10n.launchAtLoginOff)"
            ) {
                launchAtLogin.toggle()
                if let message = launchAtLogin.statusMessage {
                    notes.status = message
                }
            }

            Button {
                withAnimation(.easeOut(duration: 0.16)) { l10n.toggle() }
            } label: {
                Text(l10n.isArabic ? "EN" : "ع")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(NotahTheme.chromeInk)
                    .frame(width: 38, height: 38)
                    .background(NotahTheme.chromeSurface, in: Circle())
                    .overlay(Circle().strokeBorder(NotahTheme.chromeBorder, lineWidth: 0.8))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("\(l10n.languageTitle): \(l10n.language.displayName)")
            .accessibilityLabel(l10n.languageTitle)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(chromeCardBackground(radius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
        .shadow(color: .black.opacity(0.28), radius: 12, x: 0, y: 5)
    }

    private func dockButton(symbol: String, active: Bool, tooltip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(active ? NotahTheme.ink : NotahTheme.chromeInk.opacity(0.88))
                .frame(width: 38, height: 38)
                .background(active ? NotahTheme.accent : NotahTheme.chromeSurface, in: Circle())
                .overlay(
                    Circle().strokeBorder(active ? NotahTheme.accent.opacity(0.6) : NotahTheme.chromeBorder, lineWidth: 0.8)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .help(tooltip)
        .accessibilityLabel(tooltip)
    }

    private func chromeCardBackground(radius: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(NotahTheme.chromeFill)
        }
    }

    private var inboxCount: Int {
        notes.notes.filter { record in
            guard let id = record.folder else { return true }
            return notes.records[id]?.deleted != false
        }.count
    }

    private func folderCardRow(_ title: String, symbol: String, count: Int, scope: NotesScope) -> some View {
        let active = notes.scope == scope && resolvedQuery.isEmpty
        return Button {
            notes.scope = scope
            notes.selected = nil
            query = ""
            resolvedQuery = ""
            withAnimation(.easeOut(duration: 0.16)) { page = .notes }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(active ? NotahTheme.accent : NotahTheme.chromeMuted)
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 13.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(NotahTheme.chromeInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count)")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(active ? NotahTheme.accent : NotahTheme.chromeMuted)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(NotahTheme.chromeSurface, in: Capsule())
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(active ? NotahTheme.accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    @ViewBuilder private func noteActions(_ record: NoteRecord) -> some View {
        Button(l10n.copyNote) { copyNoteText(record) }
        Button(record.pinned ? l10n.unpinNote : l10n.pinNote) { notes.update(record.id) { $0.pinned.toggle() } }
        Button(record.folded ? l10n.unfoldNote : l10n.foldNote) { notes.update(record.id) { $0.folded.toggle() } }
        Menu(l10n.noteColor) {
            ForEach(NoteRecord.Tint.allCases, id: \.self) { tint in
                Button {
                    notes.update(record.id) { $0.tint = tint }
                } label: {
                    if record.tint == tint { Label(l10n.tintName(tint), systemImage: "checkmark") }
                    else { Text(l10n.tintName(tint)) }
                }
            }
        }
        Menu(l10n.moveToFolder) {
            Button(l10n.inbox) { notes.move(record.id, to: nil) }
            ForEach(notes.folders) { folder in
                Button(folder.displayTitle) { notes.move(record.id, to: folder.id) }
            }
        }
        Divider()
        Button(l10n.deleteNote, role: .destructive) { pendingDeletion = record }
    }

    private let noteDrag = UTType(exportedAs: "local.notah.record")
    private func provider(_ id: UUID) -> NSItemProvider {
        let item = NSItemProvider()
        let data = Data(id.uuidString.utf8)
        item.registerDataRepresentation(forTypeIdentifier: noteDrag.identifier, visibility: .ownProcess) { completion in
            completion(data, nil)
            return nil
        }
        return item
    }

    private func dropRecord(_ items: [NSItemProvider], action: @escaping (UUID) -> Void) -> Bool {
        guard let item = items.first(where: { $0.hasItemConformingToTypeIdentifier(noteDrag.identifier) }) else { return false }
        item.loadDataRepresentation(forTypeIdentifier: noteDrag.identifier) { data, _ in
            guard let data, let string = String(data: data, encoding: .utf8), let id = UUID(uuidString: string) else { return }
            DispatchQueue.main.async { action(id) }
        }
        return true
    }

    private func dropText(_ items: [NSItemProvider]) -> Bool {
        let strings = items.filter { $0.canLoadObject(ofClass: NSString.self) }
        let urls = items.filter { !$0.canLoadObject(ofClass: NSString.self) && $0.canLoadObject(ofClass: NSURL.self) }
        for item in strings {
            _ = item.loadObject(ofClass: NSString.self) { value, _ in
                guard let value = value as? String, !value.isEmpty else { return }
                DispatchQueue.main.async {
                    openNotesPage()
                    _ = notes.addNote(text: value)
                }
            }
        }
        for item in urls {
            _ = item.loadObject(ofClass: NSURL.self) { value, _ in
                guard let value = value as? URL else { return }
                DispatchQueue.main.async {
                    openNotesPage()
                    _ = notes.addNote(text: value.absoluteString)
                }
            }
        }
        return !strings.isEmpty || !urls.isEmpty
    }

    private func openNotesPage() {
        if page == .vault { vault.lock() }
        page = .notes
    }

    private func copyNoteText(_ record: NoteRecord) {
        let current = notes.records[record.id] ?? record
        let title = current.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = current.body.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = [title, body].filter { !$0.isEmpty }.joined(separator: "\n\n")
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func addNote() {
        openNotesPage()
        query = ""
        resolvedQuery = ""
        _ = notes.addNote()
    }
}

private struct NoteCardView: View {
    @ObservedObject var notes: NotesStore
    @ObservedObject private var l10n = L10n.shared
    var record: NoteRecord
    var isSelected: Bool
    var onSelect: () -> Void
    var onDelete: () -> Void

    @State private var editorHeight: CGFloat = 68
    @State private var hovered = false
    @State private var showColorPalette = false
    @State private var justCopied = false
    @FocusState private var titleFocused: Bool

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd/MM/yyyy, HH:mm"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if record.folded {
                    Button {
                        notes.update(record.id) { $0.folded = false }
                        onSelect()
                    } label: {
                        HStack(spacing: 6) {
                            Text(record.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? l10n.untitledNote : record.title)
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(NotahTheme.ink)
                                .lineLimit(1)
                            if record.pinned {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(NotahTheme.ink.opacity(0.5))
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                } else {
                    TextField(l10n.untitledNote, text: Binding(
                        get: { notes.records[record.id]?.title ?? record.title },
                        set: { value in notes.update(record.id) { $0.title = value } }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(NotahTheme.ink)
                    .focused($titleFocused)
                    .onChange(of: titleFocused) { focused in
                        if focused { onSelect() }
                    }
                    .accessibilityLabel(l10n.untitledNote)

                    if record.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(NotahTheme.ink.opacity(0.5))
                            .help(l10n.pinned)
                    }
                }

                Button {
                    notes.update(record.id) { $0.folded.toggle() }
                    if record.folded { onSelect() }
                } label: {
                    Image(systemName: record.folded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(NotahTheme.ink.opacity(0.55))
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.black.opacity(hovered ? 0.06 : 0.0))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help(record.folded ? l10n.unfoldNote : l10n.foldNote)
                .accessibilityLabel(record.folded ? l10n.unfoldNote : l10n.foldNote)
            }

            if !record.folded {
                MarkdownEditor(
                    text: Binding(
                        get: { notes.records[record.id]?.body ?? record.body },
                        set: { value in notes.update(record.id) { $0.body = value } }
                    ),
                    showMarkup: notes.showMarkup,
                    measuredHeight: $editorHeight,
                    isRTLDefault: l10n.isArabic,
                    onFocus: onSelect
                )
                .frame(height: editorHeight)
                .clipped()
                .accessibilityLabel("Markdown note body")

                Rectangle()
                    .fill(NotahTheme.ink.opacity(0.07))
                    .frame(height: 0.75)
                    .padding(.top, 2)

                if showColorPalette {
                    colorSwatchBar
                        .transition(.opacity)
                }

                cardFooter
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 11)
        .padding(.bottom, record.folded ? 11 : 9)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(NotahTheme.cardFill(record.tint))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isSelected ? NotahTheme.ink.opacity(0.20) : Color.white.opacity(0.55),
                    lineWidth: isSelected ? 1.2 : 1
                )
        )
        .shadow(color: .black.opacity(isSelected ? 0.24 : 0.16), radius: isSelected ? 12 : 8, x: 0, y: 4)
        .environment(\.colorScheme, .light)
        .onHover { isHovering in
            hovered = isHovering
        }
        .onAppear {
            if isSelected && record.title.isEmpty && record.body.isEmpty {
                DispatchQueue.main.async { titleFocused = true }
            }
        }
    }

    private var colorSwatchBar: some View {
        HStack(spacing: 8) {
            ForEach(NoteRecord.Tint.allCases, id: \.self) { tint in
                let selected = record.tint == tint
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        notes.update(record.id) { $0.tint = tint }
                        showColorPalette = false
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(NotahTheme.dotColor(tint))
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        selected ? NotahTheme.ink : NotahTheme.ink.opacity(0.22),
                                        lineWidth: selected ? 2 : 1
                                    )
                            )
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(NotahTheme.ink)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help(l10n.tintName(tint))
                .accessibilityLabel(l10n.tintName(tint))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .onHover { if $0 { NSCursor.arrow.set() } }
    }

    private var cardFooter: some View {
        HStack(spacing: 4) {
            HStack(spacing: 1) {
                footerActionButton(label: l10n.toggleMarkup, active: notes.showMarkup) {
                    notes.showMarkup.toggle()
                } content: {
                    Text("Aa")
                        .font(.system(size: 10.5, weight: .bold))
                }

                footerActionButton(label: l10n.noteColor, active: showColorPalette) {
                    withAnimation(.easeOut(duration: 0.15)) {
                        showColorPalette.toggle()
                    }
                } content: {
                    Circle()
                        .fill(NotahTheme.dotColor(record.tint))
                        .overlay(Circle().strokeBorder(NotahTheme.ink.opacity(0.35), lineWidth: 1))
                        .frame(width: 12, height: 12)
                }

                footerActionButton(label: record.pinned ? l10n.unpinNote : l10n.pinNote, active: record.pinned) {
                    notes.update(record.id) { $0.pinned.toggle() }
                } content: {
                    Image(systemName: record.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .semibold))
                }

                Menu {
                    Button(l10n.inbox) { notes.move(record.id, to: nil) }
                    ForEach(notes.folders) { folder in
                        Button(folder.displayTitle) { notes.move(record.id, to: folder.id) }
                    }
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(NotahTheme.ink.opacity(0.62))
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .pointingHandCursor()
                .help(l10n.moveToFolder)
            }

            Spacer(minLength: 2)

            Text(Self.timestampFormatter.string(from: record.modified))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(NotahTheme.ink.opacity(0.45))
                .lineLimit(1)

            Spacer(minLength: 2)

            HStack(spacing: 1) {
                footerActionButton(label: justCopied ? l10n.copied : l10n.copyNote, active: justCopied) {
                    let current = notes.records[record.id] ?? record
                    let title = current.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    let body = current.body.trimmingCharacters(in: .whitespacesAndNewlines)
                    let full = [title, body].filter { !$0.isEmpty }.joined(separator: "\n\n")
                    guard !full.isEmpty else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(full, forType: .string)
                    justCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        justCopied = false
                    }
                } content: {
                    Image(systemName: justCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                }

                footerActionButton(label: l10n.deleteNote, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5, weight: .semibold))
                }
            }
        }
        .opacity(isSelected || hovered || showColorPalette ? 1.0 : 0.62)
        .contentShape(Rectangle())
        .onHover { isHovering in
            if isHovering { NSCursor.arrow.set() }
        }
    }

    private func footerActionButton<Content: View>(
        label: String,
        active: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Button(action: action) {
            content()
                .foregroundStyle(active ? NotahTheme.cardAccent : NotahTheme.ink.opacity(0.64))
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? NotahTheme.cardAccent.opacity(0.14) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .help(label)
        .accessibilityLabel(label)
    }
}

struct NameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    var title: String
    @State var name: String
    var save: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(title).font(.title3.bold())
            TextField(l10n.namePlaceholder, text: $name).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(l10n.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l10n.save) { save(name); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(19)
        .frame(width: 300)
    }
}
