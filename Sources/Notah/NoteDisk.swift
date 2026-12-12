import Foundation

final class NoteDisk: NSObject, NSFilePresenter {
    static let queue = DispatchQueue(label: "local.notah.notes")
    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue
    var onChange: ((URL?) -> Void)?
    private var watching = false
    private struct FileStamp: Equatable {
        var modified: Date
        var size: Int
        var generation: NSObject?
    }
    private var stamps: [URL: FileStamp] = [:]
    private let fm = FileManager.default
    private let coordinateChanges: Bool

    init(root: URL, coordinateChanges: Bool = false) {
        presentedItemURL = root
        self.coordinateChanges = coordinateChanges
        let operations = OperationQueue()
        operations.maxConcurrentOperationCount = 1
        presentedItemOperationQueue = operations
        super.init()
    }

    func startWatching() {
        guard coordinateChanges, !watching else { return }
        NSFileCoordinator.addFilePresenter(self)
        watching = true
    }

    func stopWatching() {
        if watching { NSFileCoordinator.removeFilePresenter(self) }
        watching = false
    }

    func presentedSubitemDidChange(at url: URL) { onChange?(url) }
    func presentedSubitemDidAppear(at url: URL) { onChange?(url) }
    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) { onChange?(newURL) }
    func presentedSubitem(at url: URL, didGain version: NSFileVersion) { onChange?(url) }
    func presentedItemDidChange() { onChange?(nil) }

    func prepare() throws {
        guard let root = presentedItemURL else { return }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func scan(forcing changedFiles: Set<String> = []) throws -> [NoteRecord] {
        guard let root = presentedItemURL else { return [] }
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
            .contentModificationDateKey, .fileSizeKey, .generationIdentifierKey
        ]
        let files = try fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: []
        )
        let existing = Set(files)
        for file in files where file.lastPathComponent.hasPrefix(".") && file.pathExtension == "icloud" {
            let name = String(file.deletingPathExtension().lastPathComponent.dropFirst())
            let original = root.appendingPathComponent(name)
            if original.pathExtension == "json", !existing.contains(original),
               UUID(uuidString: original.deletingPathExtension().lastPathComponent) != nil {
                try? fm.startDownloadingUbiquitousItem(at: original)
            }
        }
        var result = [NoteRecord]()
        // Capture files independently so one undownloaded or damaged record cannot hide others.
        for file in files where file.pathExtension == "json" && UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil {
            let values = try? file.resourceValues(forKeys: keys)
            if values?.isUbiquitousItem == true, values?.ubiquitousItemDownloadingStatus == .notDownloaded {
                try? fm.startDownloadingUbiquitousItem(at: file)
                continue
            }
            let stamp: FileStamp?
            if let modified = values?.contentModificationDate, let size = values?.fileSize {
                stamp = FileStamp(modified: modified, size: size, generation: values?.generationIdentifier as? NSObject)
            } else {
                stamp = nil
            }
            if let stamp, stamps[file] == stamp, !changedFiles.contains(file.lastPathComponent) { continue }
            do {
                if let current = try coordinatedRead(file) {
                    let conflicts = coordinateChanges ? NSFileVersion.unresolvedConflictVersionsOfItem(at: file) ?? [] : []
                    if conflicts.isEmpty { result.append(current) }
                    else { result += try reconcileVersions(conflicts, current: current) }
                    stamps[file] = stamp
                }
            } catch {
                // Leave the original file intact. A later filesystem notification can retry it.
                NSLog("Notah: unable to read a note record (%@)", (error as NSError).domain)
            }
        }
        stamps = stamps.filter { existing.contains($0.key) }
        return result
    }

    func snapshot() throws -> [NoteRecord] {
        stamps.removeAll()
        return try scan()
    }

    func write(_ mutation: StoreMutation) throws -> [NoteRecord] {
        guard let root = presentedItemURL else { return [] }
        let file = root.appendingPathComponent(mutation.record.id.uuidString).appendingPathExtension("json")
        func apply(at url: URL) throws -> (NoteRecord, NoteRecord?) {
            let current = try read(url)
            let resolved = Self.resolve(mutation, against: current)
            if current != resolved.0 {
                try JSONEncoder().encode(resolved.0).write(to: url, options: .atomic)
            }
            return resolved
        }
        let applied: (NoteRecord, NoteRecord?)
        if coordinateChanges {
            var coordinatorError: NSError?
            var outcome: Result<(NoteRecord, NoteRecord?), Error>?
            NSFileCoordinator(filePresenter: self).coordinate(writingItemAt: file, options: [], error: &coordinatorError) { url in
                outcome = Result { try apply(at: url) }
            }
            applied = try coordinatedResult(outcome, coordinatorError)
        } else {
            applied = try apply(at: file)
        }
        let (primary, conflict) = applied
        stamps[file] = nil
        if let conflict {
            let saved = try write(StoreMutation(record: conflict, base: nil))
            return [primary] + saved
        }
        return [primary]
    }

    static func resolve(_ mutation: StoreMutation, against current: NoteRecord?) -> (NoteRecord, NoteRecord?) {
        let incoming = mutation.record
        guard let current else { return (incoming, nil) }
        if current.revision == incoming.revision { return (current, nil) }
        if current.revision == mutation.base { return (incoming, nil) }
        if current.deleted != incoming.deleted {
            let live = current.deleted ? incoming : current
            let deleted = current.deleted ? current : incoming
            return (deleted, live.kind == .note ? recovered(live) : nil)
        }
        if incoming.kind == .note, !incoming.deleted,
           incoming.title != current.title || incoming.body != current.body {
            return (current, recovered(incoming))
        }
        return (incoming, nil)
    }

    private static func recovered(_ source: NoteRecord) -> NoteRecord {
        var copy = source
        // The same conflicting revision can be discovered on both Macs.
        copy.id = source.revision
        copy.title = "\(source.displayTitle) (Recovered edit)"
        copy.previousRevision = nil
        copy.pinned = false
        return copy
    }

    private func reconcileVersions(_ versions: [NSFileVersion], current initial: NoteRecord) throws -> [NoteRecord] {
        var current = initial
        var records = [NoteRecord]()
        for version in versions {
            guard let other = try? read(version.url), other.id == current.id else { continue }
            let (winner, copy): (NoteRecord, NoteRecord?)
            if other.previousRevision == current.revision, !current.deleted {
                (winner, copy) = (other, nil)
            } else if current.previousRevision == other.revision, !other.deleted {
                (winner, copy) = (current, nil)
            } else {
                // A stable precedence prevents different Macs choosing competing winners.
                let first = current.revision.uuidString < other.revision.uuidString ? current : other
                let second = first.revision == current.revision ? other : current
                (winner, copy) = Self.resolve(StoreMutation(record: second, base: nil), against: first)
            }
            if let copy { records += try write(StoreMutation(record: copy, base: nil)) }
            if winner.revision != current.revision {
                let settled = try write(StoreMutation(record: winner, base: current.revision))
                current = settled.first ?? current
                records += settled.dropFirst()
            }
            version.isResolved = true
        }
        return [current] + records
    }

    private func coordinatedRead(_ url: URL) throws -> NoteRecord? {
        guard coordinateChanges else { return try read(url) }
        var coordinatorError: NSError?
        var outcome: Result<NoteRecord?, Error>?
        NSFileCoordinator(filePresenter: self).coordinate(readingItemAt: url, options: [], error: &coordinatorError) {
            let coordinatedURL = $0
            outcome = Result { try read(coordinatedURL) }
        }
        return try coordinatedResult(outcome, coordinatorError)
    }

    private func read(_ url: URL) throws -> NoteRecord? {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return nil
        }
        return try JSONDecoder().decode(NoteRecord.self, from: data)
    }

    private func coordinatedResult<T>(_ result: Result<T, Error>?, _ error: NSError?) throws -> T {
        if let error { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}
