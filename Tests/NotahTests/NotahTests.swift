import AppKit
import CryptoKit
import XCTest
@testable import Notah

final class NotahTests: XCTestCase {
    func testConcurrentEditingPreservesBothTextsAndRetriesAreIdempotent() throws {
        try withDirectory { root in
            let first = NoteDisk(root: root)
            let second = NoteDisk(root: root)
            let original = NoteRecord(kind: .note, title: "Handoff", body: "Original")
            _ = try first.write(StoreMutation(record: original, base: nil))

            var firstEdit = original
            firstEdit.body = "Mac A"
            firstEdit.revision = UUID()
            _ = try first.write(StoreMutation(record: firstEdit, base: original.revision))

            var secondEdit = original
            secondEdit.body = "Mac B"
            secondEdit.revision = UUID()
            let edit = StoreMutation(record: secondEdit, base: original.revision)
            _ = try second.write(edit)
            _ = try second.write(edit)

            let records = try first.scan()
            XCTAssertEqual(Set(records.map(\.body)), ["Mac A", "Mac B"])
            XCTAssertEqual(records.count, 2)
            XCTAssertEqual(records.first(where: { $0.id == secondEdit.revision })?.title, "Handoff (Recovered edit)")
            XCTAssertTrue(try first.scan().isEmpty)
        }
    }

    func testDeletedNoteStaysDeletedWhenAStaleEditArrives() throws {
        try withDirectory { root in
            let disk = NoteDisk(root: root)
            let original = NoteRecord(kind: .note, title: "Testing", body: "Before")
            _ = try disk.write(StoreMutation(record: original, base: nil))
            var removed = original
            removed.deleted = true
            removed.revision = UUID()
            _ = try disk.write(StoreMutation(record: removed, base: original.revision))
            var edit = original
            edit.revision = UUID()
            edit.body = "Offline edit"
            _ = try disk.write(StoreMutation(record: edit, base: original.revision))
            let records = try disk.scan()
            XCTAssertEqual(records.first(where: { $0.id == original.id })?.deleted, true)
            XCTAssertEqual(records.first(where: { $0.id == edit.revision })?.body, "Offline edit")
        }
    }

    func testMarkdownMarkersTasksAndFencedCode() {
        let source = """
        # خطة
        **bold** and _italic_ with ::mark::.
        [ ] first
        * [x] done
        [Reference](https://example.com)
        ```swift
        [x] is code, **not emphasis**
        ```
        """
        let document = MarkdownDocument.parse(source)
        let raw = source as NSString
        XCTAssertEqual(document.tasks.map(\.checked), [false, true])
        XCTAssertEqual(document.tasks.map { raw.substring(with: $0.range) }, ["[ ]", "[x]"])
        XCTAssertTrue(document.markers.contains(0))
        XCTAssertTrue(document.styles.contains { $0.bold && raw.substring(with: $0.range) == "bold" })
        XCTAssertTrue(document.styles.contains { $0.italic && raw.substring(with: $0.range) == "italic" })
        XCTAssertTrue(document.styles.contains { $0.link?.host == "example.com" })
        XCTAssertFalse(document.styles.contains { $0.bold && raw.substring(with: $0.range) == "not emphasis" })
        XCTAssertEqual(MarkdownDocument.parse("").tasks.count, 0)
    }

    func testMarkdownTextKitHidesMarkersWithoutChangingSource() {
        _ = NSApplication.shared
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 350, height: 300))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let editor = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: 350, height: 300), textContainer: container)
        layout.delegate = editor
        let source = "# Heading\n\n[ ] An actual task"
        editor.string = source
        editor.parseAndStyle()
        layout.ensureLayout(for: container)
        XCTAssertTrue(layout.propertyForGlyph(at: 0).contains(.null))
        XCTAssertEqual(editor.string, source)
        editor.markupVisible = true
        layout.ensureLayout(for: container)
        XCTAssertFalse(layout.propertyForGlyph(at: 0).contains(.null))
        XCTAssertEqual(editor.string, source)
    }

    func testMarkdownRTLDetectionAndSmartListContinuation() {
        XCTAssertEqual(MarkdownDocument.paragraphDirection(for: "- أول حاجة", fallback: .leftToRight), .rightToLeft)
        XCTAssertEqual(MarkdownDocument.paragraphDirection(for: "[ ] مهمة سريعة", fallback: .leftToRight), .rightToLeft)
        XCTAssertEqual(MarkdownDocument.paragraphDirection(for: "1. خطوة أولى", fallback: .leftToRight), .rightToLeft)
        XCTAssertEqual(MarkdownDocument.paragraphDirection(for: "- First English item", fallback: .rightToLeft), .leftToRight)
        XCTAssertEqual(MarkdownDocument.paragraphDirection(for: "- ", fallback: .rightToLeft), .rightToLeft)

        _ = NSApplication.shared
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 350, height: 300))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let editor = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: 350, height: 300), textContainer: container)
        layout.delegate = editor

        // Bullet continuation & exit on empty bullet
        editor.string = "- أول نقطة"
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertNewline(nil)
        XCTAssertEqual(editor.string, "- أول نقطة\n- ")
        editor.insertNewline(nil)
        XCTAssertEqual(editor.string, "- أول نقطة\n")

        // Numbered list auto-increment
        editor.string = "1. خطوة"
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertNewline(nil)
        XCTAssertEqual(editor.string, "1. خطوة\n2. ")

        // Todo auto-space after `]` and continuation
        editor.string = "[ "
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        editor.insertText("]", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(editor.string, "[ ] ")
        editor.insertText("أ", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(editor.string, "[ ] أ")
        XCTAssertEqual(MarkdownDocument.parse(editor.string).tasks.count, 1)
        editor.insertNewline(nil)
        XCTAssertEqual(editor.string, "[ ] أ\n[ ] ")
    }

    func testCoordinatedNotesFolderRoundTrip() throws {
        guard ProcessInfo.processInfo.environment["NOTAH_TEST_COORDINATION"] == "1" else {
            throw XCTSkip("Run with NOTAH_TEST_COORDINATION=1 in a normal macOS session to exercise file coordination.")
        }
        try withDirectory { root in
            let disk = NoteDisk(root: root, coordinateChanges: true)
            disk.startWatching()
            defer { disk.stopWatching() }
            let original = NoteRecord(kind: .note, title: "Coordinated note", body: "[ ] Do this task")
            _ = try disk.write(StoreMutation(record: original, base: nil))
            let reader = NoteDisk(root: root, coordinateChanges: true)
            XCTAssertEqual(try reader.scan().map(\.body), [original.body])
            var changed = original
            changed.body = "[x] Do this task"
            changed.revision = UUID()
            _ = try disk.write(StoreMutation(record: changed, base: original.revision))
            XCTAssertEqual(try reader.scan().map(\.body), [changed.body])
        }
    }

    func testVaultBackupRestoresMultilineSecretAndRejectsWrongPasswordOrTampering() throws {
        let section = VaultSection(name: "Servers")
        let secret = VaultItem(section: section.id, title: "SSH", kind: .key, value: "first line\nsecond line")
        let contents = VaultContents(sections: [section], items: [secret])
        let password = "a known test passphrase"
        let archive = try VaultDisk.encryptedBackup(contents, password: password)
        XCTAssertNil(archive.range(of: Data(secret.value.utf8)))
        XCTAssertEqual(try VaultDisk.openBackup(archive, password: password), contents)
        XCTAssertThrowsError(try VaultDisk.openBackup(archive, password: "incorrect passphrase"))
        var changed = archive
        changed[changed.index(before: changed.endIndex)] ^= 1
        XCTAssertThrowsError(try VaultDisk.openBackup(changed, password: password))
    }

    func testLocalVaultFileContainsNoPlaintext() throws {
        try withDirectory { root in
            let file = root.appendingPathComponent("Vault.enc")
            let vault = VaultDisk(file: file)
            let contents = VaultContents(items: [VaultItem(title: "Example title", value: "a local test secret")])
            try vault.save(contents, key: SymmetricKey(size: .bits256))
            let ciphertext = try Data(contentsOf: file)
            XCTAssertNil(ciphertext.range(of: Data("a local test secret".utf8)))
            XCTAssertNil(ciphertext.range(of: Data("Example title".utf8)))
        }
    }

    func testBackupMergeKeepsExistingItemsAndSections() {
        let section = VaultSection(name: "Section")
        let item = VaultItem(section: section.id, title: "Original", value: "existing")
        let current = VaultContents(sections: [section], items: [item])
        var backup = current
        backup.items[0].value = "old version"
        let merged = current.merging(backup)
        XCTAssertEqual(merged.sections, [section])
        XCTAssertEqual(merged.items.first, item)
        XCTAssertEqual(merged.items.last?.value, "old version")
        XCTAssertEqual(merged.items.count, 2)
        XCTAssertEqual(merged.merging(backup), merged)
    }

    private func withDirectory(_ test: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try test(root)
    }
}
