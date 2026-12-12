import AppKit
import Combine
import Foundation

enum NotesScope: Hashable {
    case all, inbox, folder(UUID)
}

final class NotesStore: ObservableObject {
    @Published private(set) var records: [UUID: NoteRecord] = [:]
    @Published private(set) var libraryName = "On this Mac"
    @Published var status: String?
    @Published var scope = NotesScope.all
    @Published var selected: UUID?
    @Published var showMarkup = false

    private let localRoot: URL
    private var disk: NoteDisk
    private var pending: [UUID: StoreMutation] = [:]
    private var inFlight: [UUID: StoreMutation] = [:]
    private var saveJob: DispatchWorkItem?
    private var refreshJob: DispatchWorkItem?
    private var changedFiles: Set<String> = []
    private var retryJob: DispatchWorkItem?
    private static let bookmarkKey = "notesLibraryBookmark"

    init() {
        localRoot = NotahPaths.applicationSupport.appendingPathComponent("Notes", isDirectory: true)
        var initialRoot = localRoot
        if let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) {
            var stale = false
            if let saved = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) {
                initialRoot = saved
                if stale, let renewed = try? saved.bookmarkData(options: .minimalBookmark) {
                    UserDefaults.standard.set(renewed, forKey: Self.bookmarkKey)
                }
            }
        }
        disk = NoteDisk(root: initialRoot, coordinateChanges: initialRoot != localRoot)
        libraryName = initialRoot == localRoot ? "On this Mac" : initialRoot.deletingLastPathComponent().lastPathComponent
        attach(disk)
    }

    var folders: [NoteRecord] { ordered(records.values.filter { $0.kind == .folder && !$0.deleted }) }
    var notes: [NoteRecord] { records.values.filter { $0.kind == .note && !$0.deleted } }

    func visibleNotes(query: String) -> [NoteRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return ordered(notes.filter {
                $0.title.localizedStandardContains(trimmed) || $0.body.localizedStandardContains(trimmed)
            })
        }
        switch scope {
        case .all: return ordered(notes)
        case .inbox: return ordered(notes.filter { record in
            guard let id = record.folder else { return true }
            return records[id]?.deleted != false
        })
        case .folder(let id): return ordered(notes.filter { $0.folder == id })
        }
    }

    func folderName(for id: UUID?) -> String {
        id.flatMap { records[$0] }.flatMap { $0.deleted ? nil : $0.displayTitle } ?? "Inbox"
    }

    @discardableResult
    func addNote(text: String = "") -> UUID {
        var folder: UUID?
        if case .folder(let id) = scope { folder = id }
        var record = NoteRecord(kind: .note, title: "", body: text, folder: folder)
        record.order = nextOrder(kind: .note, folder: folder)
        stage(record)
        selected = record.id
        return record.id
    }

    func addFolder(title: String) {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var record = NoteRecord(kind: .folder, title: title)
        record.order = nextOrder(kind: .folder, folder: nil)
        stage(record)
        scope = .folder(record.id)
        selected = nil
    }

    func update(_ id: UUID, _ edit: (inout NoteRecord) -> Void) {
        guard let previous = records[id], !previous.deleted else { return }
        var record = previous
        edit(&record)
        if previous != record { stage(record) }
    }

    func delete(_ record: NoteRecord) {
        if record.kind == .folder {
            let children = notes.filter { $0.folder == record.id }
            for child in children { move(child.id, to: nil) }
            if scope == .folder(record.id) { scope = .inbox }
        }
        update(record.id) { $0.deleted = true }
        if selected == record.id { selected = nil }
    }

    func move(_ id: UUID, to folder: UUID?) {
        guard records[id]?.kind == .note else { return }
        if let folder, records[folder]?.kind != .folder || records[folder]?.deleted != false { return }
        let order = nextOrder(kind: .note, folder: folder)
        update(id) {
            $0.folder = folder
            $0.order = order
        }
    }

    func reorder(_ id: UUID, before otherID: UUID) {
        guard id != otherID, let other = records[otherID],
              let moving = records[id], moving.kind == other.kind else { return }
        var siblings = ordered(records.values.filter {
            !$0.deleted && $0.kind == other.kind && $0.folder == other.folder && $0.pinned == other.pinned && $0.id != id
        })
        guard let position = siblings.firstIndex(where: { $0.id == otherID }) else { return }
        siblings.insert(moving, at: position)
        for (index, record) in siblings.enumerated() {
            update(record.id) {
                $0.folder = other.folder
                $0.pinned = other.pinned
                $0.order = (index + 1) * 100
            }
        }
    }

    func chooseLibrary() {
        let chooser = NSOpenPanel()
        chooser.canChooseDirectories = true
        chooser.canChooseFiles = false
        chooser.canCreateDirectories = true
        chooser.message = "Choose a dedicated folder in iCloud Drive. Select the same folder on each Mac."
        chooser.prompt = "Use Folder"
        let drive = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: drive.path) { chooser.directoryURL = drive }
        guard chooser.runModal() == .OK, let chosen = chooser.url else { return }
        let root = chosen.appendingPathComponent("Notah Library", isDirectory: true).standardizedFileURL
        guard root != disk.presentedItemURL else { return }
        if root.path.hasPrefix(NotahPaths.applicationSupport.path + "/") {
            status = "Choose a folder outside Notah’s application data."
            return
        }
        guard flushBeforeClosing() else { return }
        let next = NoteDisk(root: root, coordinateChanges: true)
        do {
            let previous = disk
            let migrateLocal = previous.presentedItemURL == localRoot
            let (imported, bookmark) = try NoteDisk.queue.sync {
                try next.prepare()
                let bookmark = try root.bookmarkData(options: .minimalBookmark)
                if migrateLocal {
                    for record in try previous.snapshot() {
                        _ = try next.write(StoreMutation(record: record, base: nil))
                    }
                }
                return (try next.scan(), bookmark)
            }
            disk.stopWatching()
            disk = next
            UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
            records = Dictionary(imported.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            changedFiles.removeAll()
            libraryName = chosen.lastPathComponent
            scope = .all
            selected = nil
            attach(next)
        } catch {
            status = "Couldn’t open the sync folder. \(error.localizedDescription)"
        }
    }

    func refresh() { requestRefresh() }

    func flushBeforeClosing() -> Bool {
        saveJob?.cancel()
        retryJob?.cancel()
        // The serial worker finishes earlier in-flight writes before this retry.
        let work = Array(inFlight.values) + pending.values
        guard !work.isEmpty else { return true }
        let target = disk
        do {
            let results = try NoteDisk.queue.sync {
                try work.flatMap { try target.write($0) }
            }
            inFlight.removeAll()
            pending.removeAll()
            merge(results)
            return true
        } catch {
            status = "Some changes are still waiting to save. \(error.localizedDescription)"
            scheduleRetry()
            return false
        }
    }

    private func ordered(_ source: [NoteRecord]) -> [NoteRecord] {
        source.sorted {
            if $0.pinned != $1.pinned { return $0.pinned }
            if $0.order != $1.order { return $0.order < $1.order }
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    private func nextOrder(kind: NoteRecord.Kind, folder: UUID?) -> Int {
        (records.values.lazy.filter { $0.kind == kind && $0.folder == folder && !$0.deleted }.map(\.order).max() ?? 0) + 100
    }

    private func stage(_ incoming: NoteRecord) {
        let original = records[incoming.id]
        let base = pending[incoming.id].map(\.base) ?? original?.revision
        var record = incoming
        record.previousRevision = base
        record.revision = UUID()
        record.modified = Date()
        pending[record.id] = StoreMutation(record: record, base: base)
        records[record.id] = record
        saveJob?.cancel()
        let job = DispatchWorkItem { [weak self] in self?.save() }
        saveJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: job)
    }

    private func attach(_ target: NoteDisk) {
        target.onChange = { [weak self, weak target] url in
            DispatchQueue.main.async {
                guard let self, self.disk === target else { return }
                if let url { self.changedFiles.insert(url.lastPathComponent) }
                self.requestRefresh()
            }
        }
        NoteDisk.queue.async { [weak self] in
            do {
                try target.prepare()
                DispatchQueue.main.async { [weak self = self] in
                    guard let self, self.disk === target else { return }
                    target.startWatching()
                    self.requestRefresh()
                }
            } catch {
                DispatchQueue.main.async { [weak self = self] in
                    guard let self, self.disk === target else { return }
                    self.status = "Can’t open the notes folder. \(error.localizedDescription)"
                }
            }
        }
    }

    private func requestRefresh() {
        refreshJob?.cancel()
        let job = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let target = self.disk
            let changed = self.changedFiles
            self.changedFiles.removeAll()
            NoteDisk.queue.async { [weak self] in
                let result = Result { try target.scan(forcing: changed) }
                DispatchQueue.main.async { [weak self = self] in
                    guard let self, self.disk === target else { return }
                    switch result {
                    case .success(let updates): self.merge(updates)
                    case .failure(let error): self.status = "Sync folder unavailable. \(error.localizedDescription)"
                    }
                }
            }
        }
        refreshJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: job)
    }

    private func save() {
        guard inFlight.isEmpty, !pending.isEmpty else { return }
        let work = pending
        let target = disk
        pending.removeAll()
        inFlight = work
        NoteDisk.queue.async { [weak self] in
            let outcomes = work.map { (id, mutation) in (id, Result { try target.write(mutation) }) }
            DispatchQueue.main.async { [weak self = self] in
                guard let self, self.disk === target, self.inFlight.keys == work.keys else { return }
                self.inFlight.removeAll()
                var retryNeeded = false
                for (id, result) in outcomes {
                    switch result {
                    case .success(let updates): self.merge(updates)
                    case .failure(let error):
                        let original = work[id]
                        if let newer = self.pending[id] {
                            self.pending[id] = StoreMutation(record: newer.record, base: original?.base)
                        } else {
                            self.pending[id] = original
                        }
                        self.status = "Some changes are still waiting to save. \(error.localizedDescription)"
                        retryNeeded = true
                    }
                }
                if retryNeeded {
                    self.scheduleRetry()
                } else if !self.pending.isEmpty {
                    self.save()
                }
            }
        }
    }

    private func scheduleRetry() {
        let job = DispatchWorkItem { [weak self] in self?.save() }
        retryJob?.cancel()
        retryJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: job)
    }

    private func merge(_ incoming: [NoteRecord]) {
        var updated = records
        for record in incoming where pending[record.id] == nil && inFlight[record.id] == nil {
            updated[record.id] = record
        }
        if updated != records { records = updated }
        if let selected, records[selected]?.deleted == true { self.selected = nil }
        if case .folder(let id) = scope, records[id]?.deleted == true { scope = .inbox }
    }
}
