import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct VaultView: View {
    @ObservedObject var store: VaultStore
    @ObservedObject private var l10n = L10n.shared
    @State private var section: UUID?
    @State private var categoryPrompt: CategoryPrompt?
    @State private var itemEditor: VaultItem?
    @State private var backupPrompt: BackupOperation?
    @State private var deletion: VaultItem?

    private struct CategoryPrompt: Identifiable {
        var id = UUID()
        var match: VaultSection?
    }

    private enum BackupOperation: String, Identifiable {
        case export, restore
        var id: Self { self }
    }

    var body: some View {
        Group {
            if let contents = store.contents { unlocked(contents) } else { locked }
        }
        .environment(\.colorScheme, .dark)
        .sheet(item: $categoryPrompt) { prompt in
            NameSheet(title: prompt.match == nil ? l10n.newSection : l10n.renameSection, name: prompt.match?.name ?? "") { value in
                if let section = prompt.match { store.renameSection(section.id, to: value) }
                else { store.addSection(value) }
            }
            .environment(\.layoutDirection, l10n.layoutDirection)
        }
        .sheet(item: $itemEditor) { item in
            VaultItemSheet(item: item, sections: store.contents?.sections ?? []) { store.put($0) }
                .environment(\.layoutDirection, l10n.layoutDirection)
        }
        .sheet(item: $backupPrompt) { operation in
            BackupPasswordSheet(
                title: operation == .export ? l10n.exportBackup : l10n.restoreBackup,
                exporting: operation == .export
            ) { password in
                DispatchQueue.main.async { chooseBackup(operation, password: password) }
            }
            .environment(\.layoutDirection, l10n.layoutDirection)
        }
        .onChange(of: store.contents == nil) { locked in
            if locked {
                categoryPrompt = nil
                itemEditor = nil
                backupPrompt = nil
                deletion = nil
                section = nil
            }
        }
        .confirmationDialog(l10n.deleteSecretConfirm, isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), titleVisibility: .visible) {
            Button(l10n.delete, role: .destructive) {
                if let id = deletion?.id { store.delete(id) }
                deletion = nil
            }
            Button(l10n.cancel, role: .cancel) { deletion = nil }
        }
    }

    private func chromeBackground(radius: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(NotahTheme.chromeFill)
        }
    }

    private var locked: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(NotahTheme.accent.opacity(0.18))
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(NotahTheme.accent)
            }
            .frame(width: 60, height: 60)

            Text(l10n.vaultIsLocked)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(NotahTheme.chromeInk)
            Text(l10n.vaultLocalHint)
                .font(.system(size: 12))
                .foregroundStyle(NotahTheme.chromeMuted)
                .multilineTextAlignment(.center)

            Button { store.unlock() } label: {
                Label(l10n.unlockVault, systemImage: "lock.open.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .foregroundStyle(NotahTheme.ink)
                    .background(NotahTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .disabled(store.busy)

            if store.busy { ProgressView().controlSize(.small) }
            if let message = store.message {
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(NotahTheme.accent)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(chromeBackground(radius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
        .shadow(color: .black.opacity(0.24), radius: 12, x: 0, y: 5)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func unlocked(_ contents: VaultContents) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Text(section.flatMap { id in contents.sections.first(where: { $0.id == id })?.name } ?? l10n.allSecrets)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(NotahTheme.chromeInk)
                        .lineLimit(1)
                    Spacer()
                    Menu {
                        Button(l10n.exportBackup) { backupPrompt = .export }
                        Button(l10n.restoreBackup) { backupPrompt = .restore }
                    } label: {
                        Image(systemName: "externaldrive")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(NotahTheme.chromeInk.opacity(0.82))
                            .frame(width: 26, height: 26)
                            .background(NotahTheme.chromeSurface, in: Circle())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(store.busy)
                    .pointingHandCursor()
                    .help(l10n.encryptedBackups)

                    ChromeIconButton(symbol: "plus", label: l10n.newSecret, size: 26) {
                        itemEditor = VaultItem(section: section)
                    }
                    .disabled(store.busy)

                    ChromeIconButton(symbol: "lock.fill", label: l10n.lockVault, size: 26) {
                        store.lock()
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        sectionChip(l10n.allChip, id: nil)
                        ForEach(contents.sections) { entry in
                            sectionChip(entry.name, id: entry.id)
                                .contextMenu {
                                    Button(l10n.renameSection) { categoryPrompt = CategoryPrompt(match: entry) }.disabled(store.busy)
                                    Button(l10n.removeSection, role: .destructive) {
                                        store.deleteSection(entry.id)
                                        if section == entry.id { section = nil }
                                    }.disabled(store.busy)
                                }
                        }
                        Button { categoryPrompt = CategoryPrompt() } label: {
                            Label(l10n.addSection, systemImage: "plus")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(NotahTheme.accent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(NotahTheme.accent.opacity(0.16), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .disabled(store.busy)
                    }
                }
            }
            .padding(11)
            .background(chromeBackground(radius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
            .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 4)

            if store.busy || store.message != nil {
                HStack(spacing: 8) {
                    if store.busy { ProgressView().controlSize(.small) }
                    if let message = store.message {
                        Text(message)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NotahTheme.accent)
                            .lineLimit(2)
                        Spacer()
                        IconButton(symbol: "xmark", label: l10n.dismiss) { store.message = nil }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(chromeBackground(radius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
            }

            let visible = contents.items.filter { section == nil || $0.section == section }
            if visible.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(NotahTheme.accent)
                    Text(l10n.noSecretsYet)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(NotahTheme.chromeInk)
                    Button { itemEditor = VaultItem(section: section) } label: {
                        Label(l10n.addSecret, systemImage: "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .foregroundStyle(NotahTheme.ink)
                            .background(NotahTheme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .disabled(store.busy)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(chromeBackground(radius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
                .shadow(color: .black.opacity(0.20), radius: 8, x: 0, y: 3)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 9) {
                        ForEach(visible) { item in
                            itemRow(item)
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func sectionChip(_ title: String, id: UUID?) -> some View {
        let active = section == id
        return Button { section = id } label: {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? NotahTheme.ink : NotahTheme.chromeInk.opacity(0.84))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? NotahTheme.accent : NotahTheme.chromeSurface, in: Capsule())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    private func itemRow(_ item: VaultItem) -> some View {
        HStack(spacing: 8) {
            Button { itemEditor = item } label: {
                HStack(spacing: 10) {
                    Image(systemName: item.kind == .key ? "key.fill" : item.kind == .password ? "lock.fill" : "doc.text.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(NotahTheme.accent)
                        .frame(width: 26, height: 26)
                        .background(NotahTheme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(NotahTheme.chromeInk)
                            .lineLimit(1)
                        Text(item.kind.rawValue)
                            .font(.system(size: 11))
                            .foregroundStyle(NotahTheme.chromeMuted)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .disabled(store.busy)

            IconButton(symbol: "doc.on.doc", label: l10n.copySecret) {
                let pasteboard = NSPasteboard.general
                pasteboard.prepareForNewContents(with: .currentHostOnly)
                if pasteboard.setString(item.value, forType: .string) {
                    store.message = l10n.secretCopied
                }
            }
            Menu {
                Button(l10n.editAction) { itemEditor = item }
                Button(l10n.delete, role: .destructive) { deletion = item }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(NotahTheme.chromeMuted)
                    .frame(width: 22, height: 24)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .pointingHandCursor()
            .disabled(store.busy)
        }
        .padding(11)
        .background(chromeBackground(radius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(NotahTheme.chromeBorder))
        .shadow(color: .black.opacity(0.20), radius: 8, x: 0, y: 3)
    }

    private func chooseBackup(_ operation: BackupOperation, password: String) {
        guard store.contents != nil else { return }
        if operation == .export {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Notah Vault.notahvault"
            panel.message = "Save this encrypted file where you can find it if you change Macs."
            panel.canCreateDirectories = true
            panel.allowedContentTypes = [UTType(exportedAs: "local.notah.vault-backup", conformingTo: .data)]
            if panel.runModal() == .OK, let url = panel.url {
                store.export(password: password, to: url)
            }
        } else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowedContentTypes = [UTType(exportedAs: "local.notah.vault-backup", conformingTo: .data)]
            panel.message = "Choose an encrypted Notah backup. Restoring keeps your existing secrets."
            if panel.runModal() == .OK, let url = panel.url {
                store.restore(password: password, from: url)
            }
        }
    }
}

private struct VaultItemSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    @State var item: VaultItem
    var sections: [VaultSection]
    var save: (VaultItem) -> Void
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(l10n.secretSheetTitle).font(.title3.bold())
            TextField(l10n.titlePlaceholder, text: $item.title).textFieldStyle(.roundedBorder)
            HStack {
                Picker(l10n.typeLabel, selection: $item.kind) {
                    ForEach(VaultItem.Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker(l10n.sectionLabel, selection: $item.section) {
                    Text(l10n.uncategorized).tag(Optional<UUID>.none)
                    ForEach(sections) { entry in Text(entry.name).tag(Optional(entry.id)) }
                }
            }
            if item.kind == .password {
                TextField(l10n.usernamePlaceholder, text: $item.username).textFieldStyle(.roundedBorder)
            }
            HStack {
                Text(item.kind.rawValue).font(.system(size: 12, weight: .medium))
                Spacer()
                Button(revealed ? l10n.hide : l10n.reveal) { revealed.toggle() }.buttonStyle(.link)
            }
            if item.kind == .password {
                Group {
                    if revealed { TextField(l10n.passwordPlaceholder, text: $item.value) }
                    else { SecureField(l10n.passwordPlaceholder, text: $item.value) }
                }.textFieldStyle(.roundedBorder)
            } else if revealed || item.value.isEmpty {
                TextEditor(text: $item.value)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 100)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.white.opacity(0.18)))
                    .accessibilityLabel(item.kind.rawValue)
            } else {
                Text("••••••••").foregroundStyle(NotahTheme.chromeMuted)
            }
            TextField(l10n.notesPlaceholder, text: $item.notes).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(l10n.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l10n.save) {
                    save(item)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || item.value.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 340)
        .onAppear {
            if item.kind != .password && item.value.isEmpty { revealed = true }
        }
        .onChange(of: item.kind) { _ in
            if item.kind != .password && item.value.isEmpty { revealed = true }
        }
    }
}

private struct BackupPasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = L10n.shared
    var title: String
    var exporting: Bool
    var submit: (String) -> Void
    @State private var password = ""
    @State private var confirmation = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold())
            Text(exporting ? l10n.exportPassphraseHint : l10n.restorePassphraseHint)
                .foregroundStyle(NotahTheme.chromeMuted).font(.system(size: 12))
            SecureField(l10n.backupPassphrase, text: $password).textFieldStyle(.roundedBorder)
            if exporting {
                SecureField(l10n.confirmPassphrase, text: $confirmation).textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                Button(l10n.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l10n.continueLabel) {
                    submit(password)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(password.isEmpty || (exporting && (password.count < 12 || password != confirmation)))
            }
        }
        .padding(19)
        .frame(width: 320)
    }
}
