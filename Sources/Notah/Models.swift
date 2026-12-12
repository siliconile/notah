import Foundation

struct NoteRecord: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case note, folder }
    enum Tint: String, Codable, CaseIterable { case neutral, amber, fern, sky, rose, lilac }

    var id = UUID()
    var kind: Kind
    var title: String
    var body = ""
    var folder: UUID?
    var tint = Tint.neutral
    var pinned = false
    var folded = false
    var order = 0
    var deleted = false
    var revision = UUID()
    var previousRevision: UUID?
    var modified = Date()

    var displayTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (kind == .folder ? "Untitled folder" : "Untitled note") : title
    }
}

struct StoreMutation {
    var record: NoteRecord
    var base: UUID?
}

enum NotahPaths {
    static let identifier = "local.notah.mac"
    static var applicationSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Notah", isDirectory: true)
    }
}
