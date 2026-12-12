import AppKit
import Combine
import CommonCrypto
import CryptoKit
import Foundation
import LocalAuthentication
import Security

struct VaultSection: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
}

struct VaultItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case password = "Password", key = "Key", secureNote = "Secure note"
        var id: Self { self }
    }

    var id = UUID()
    var section: UUID?
    var title = ""
    var kind = Kind.password
    var username = ""
    var value = ""
    var notes = ""
}

struct VaultContents: Codable, Equatable {
    var sections: [VaultSection] = []
    var items: [VaultItem] = []

    func merging(_ backup: Self) -> Self {
        var result = self
        var sectionIDs: [UUID: UUID] = [:]
        for section in backup.sections {
            if let existing = result.sections.first(where: { $0.id == section.id && $0.name == section.name }) {
                sectionIDs[section.id] = existing.id
            } else if let existing = result.sections.first(where: { $0.name == section.name }) {
                sectionIDs[section.id] = existing.id
            } else {
                var imported = section
                if result.sections.contains(where: { $0.id == imported.id }) { imported.id = UUID() }
                result.sections.append(imported)
                sectionIDs[section.id] = imported.id
            }
        }
        for item in backup.items {
            var imported = item
            imported.section = item.section.flatMap { sectionIDs[$0] }
            if result.items.contains(imported) { continue }
            if result.items.contains(where: { $0.id == imported.id }) {
                imported.title += " (Imported)"
                if result.items.contains(where: { existing in
                    var candidate = imported
                    candidate.id = existing.id
                    return candidate == existing
                }) { continue }
                imported.id = UUID()
            }
            result.items.append(imported)
        }
        return result
    }
}

enum VaultFailure: LocalizedError {
    case keychain(OSStatus), missingKey, invalidArchive, invalidPassword, fileTooLarge, randomFailure

    var errorDescription: String? {
        switch self {
        case .keychain(let status):
            return (SecCopyErrorMessageString(status, nil) as String?) ?? "Couldn’t access the local Keychain."
        case .missingKey:
            return "This vault’s Keychain key is unavailable. Restore from an encrypted backup."
        case .invalidArchive:
            return "This file is damaged or isn’t a supported Notah backup."
        case .invalidPassword:
            return "The password is incorrect or the backup has changed."
        case .fileTooLarge:
            return "The vault or backup is too large to open."
        case .randomFailure:
            return "macOS couldn’t generate a secure random value."
        }
    }
}

struct VaultDisk {
    private static let localAAD = Data("Notah encrypted vault v1".utf8)
    private static let backupHeader = Data("NOTAHBK1".utf8)
    private static let maxSize = 64 * 1024 * 1024
    private static let rounds: UInt32 = 600_000
    private static let saltSize = 16
    let file: URL

    init(file: URL = NotahPaths.applicationSupport.appendingPathComponent("Vault.enc")) {
        self.file = file
    }

    func unlock() throws -> (VaultContents, SymmetricKey) {
        let existing = FileManager.default.fileExists(atPath: file.path)
        let key = try Self.deviceKey(create: !existing)
        guard existing else { return (VaultContents(), key) }
        let encrypted = try Self.readBounded(file)
        var plain = try AES.GCM.open(AES.GCM.SealedBox(combined: encrypted), using: key, authenticating: Self.localAAD)
        defer { plain.resetBytes(in: 0..<plain.count) }
        return (try JSONDecoder().decode(VaultContents.self, from: plain), key)
    }

    func save(_ contents: VaultContents, key: SymmetricKey) throws {
        var plain = try JSONEncoder().encode(contents)
        defer { plain.resetBytes(in: 0..<plain.count) }
        guard plain.count < Self.maxSize - 128 else { throw VaultFailure.fileTooLarge }
        let encrypted = try AES.GCM.seal(plain, using: key, authenticating: Self.localAAD)
        guard let combined = encrypted.combined else { throw VaultFailure.invalidArchive }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try combined.write(to: file, options: .atomic)
    }

    static func export(_ contents: VaultContents, password: String, to url: URL) throws {
        try encryptedBackup(contents, password: password).write(to: url, options: .atomic)
    }

    static func restore(from url: URL, password: String) throws -> VaultContents {
        try openBackup(readBounded(url), password: password)
    }

    static func encryptedBackup(_ contents: VaultContents, password: String) throws -> Data {
        let salt = try random(count: saltSize)
        let header = backupHeader + salt
        let key = try backupKey(password: password, salt: salt)
        var plaintext = try JSONEncoder().encode(contents)
        defer { plaintext.resetBytes(in: 0..<plaintext.count) }
        guard plaintext.count < maxSize - 128 else { throw VaultFailure.fileTooLarge }
        let box = try AES.GCM.seal(plaintext, using: key, authenticating: header)
        guard let combined = box.combined else { throw VaultFailure.invalidArchive }
        return header + combined
    }

    static func openBackup(_ data: Data, password: String) throws -> VaultContents {
        let headerSize = backupHeader.count + saltSize
        guard data.count < maxSize, data.starts(with: backupHeader), data.count >= headerSize + 28 else {
            throw VaultFailure.invalidArchive
        }
        let header = Data(data.prefix(headerSize))
        let key = try backupKey(password: password, salt: Data(header.suffix(saltSize)))
        let box = try AES.GCM.SealedBox(combined: data.dropFirst(headerSize))
        var plaintext: Data
        do { plaintext = try AES.GCM.open(box, using: key, authenticating: header) }
        catch { throw VaultFailure.invalidPassword }
        defer { plaintext.resetBytes(in: 0..<plaintext.count) }
        let contents = try JSONDecoder().decode(VaultContents.self, from: plaintext)
        let sectionIDs = Set(contents.sections.map(\.id))
        guard sectionIDs.count == contents.sections.count,
              Set(contents.items.map(\.id)).count == contents.items.count,
              contents.items.allSatisfy({ $0.section.map(sectionIDs.contains) ?? true }) else {
            throw VaultFailure.invalidArchive
        }
        return contents
    }

    private static func readBounded(_ url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        guard size < maxSize else { throw VaultFailure.fileTooLarge }
        try handle.seek(toOffset: 0)
        let data = try handle.read(upToCount: maxSize) ?? Data()
        guard data.count < maxSize else { throw VaultFailure.fileTooLarge }
        return data
    }

    private static func backupKey(password: String, salt: Data) throws -> SymmetricKey {
        var secret = Data(password.precomposedStringWithCanonicalMapping.utf8)
        var bytes = Data(count: 32)
        defer {
            secret.resetBytes(in: 0..<secret.count)
            bytes.resetBytes(in: 0..<bytes.count)
        }
        let inputLength = secret.count
        let outputLength = bytes.count
        let result = secret.withUnsafeBytes { input in
            salt.withUnsafeBytes { saltBytes in
                bytes.withUnsafeMutableBytes { output in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2), input.bindMemory(to: Int8.self).baseAddress,
                        inputLength, saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                        output.bindMemory(to: UInt8.self).baseAddress, outputLength
                    )
                }
            }
        }
        guard result == kCCSuccess else { throw VaultFailure.invalidPassword }
        return SymmetricKey(data: bytes)
    }

    private static func random(count: Int) throws -> Data {
        var data = Data(count: count)
        let status = data.withUnsafeMutableBytes { bytes -> OSStatus in
            guard let pointer = bytes.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, pointer)
        }
        guard status == errSecSuccess else { throw VaultFailure.randomFailure }
        return data
    }

    private static func deviceKey(create: Bool) throws -> SymmetricKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: NotahPaths.identifier + ".vault",
            kSecAttrAccount as String: "vault-device-key-v1",
            kSecAttrSynchronizable as String: false
        ]
        var item: CFTypeRef?
        var read = query
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        let status = SecItemCopyMatching(read as CFDictionary, &item)
        if status == errSecSuccess {
            guard let data = item as? Data, data.count == 32 else { throw VaultFailure.missingKey }
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound else { throw VaultFailure.keychain(status) }
        guard create else { throw VaultFailure.missingKey }
        let key = SymmetricKey(size: .bits256)
        var write = query
        write[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        let added = SecItemAdd(write as CFDictionary, nil)
        if added == errSecDuplicateItem { return try deviceKey(create: false) }
        guard added == errSecSuccess else { throw VaultFailure.keychain(added) }
        return key
    }
}

final class VaultStore: ObservableObject {
    @Published private(set) var contents: VaultContents?
    @Published private(set) var busy = false
    @Published var message: String?

    private let storage = VaultDisk()
    private let queue = DispatchQueue(label: "local.notah.vault", qos: .userInitiated)
    private var key: SymmetricKey?
    private var generation = UUID()
    private var authentication: LAContext?

    func unlock() {
        guard !busy, contents == nil else { return }
        let context = LAContext()
        authentication = context
        let token = generation
        busy = true
        message = nil
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your Notah vault") { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self, token == self.generation else { return }
                self.authentication = nil
                guard success else {
                    self.message = error?.localizedDescription ?? "Authentication couldn’t be completed."
                    self.busy = false
                    return
                }
                self.run { try self.storage.unlock() } completion: { value in
                    self.key = value.1
                    self.contents = value.0
                }
            }
        }
    }

    func lock() {
        generation = UUID()
        authentication?.invalidate()
        authentication = nil
        contents = nil
        key = nil
        busy = false
        message = nil
    }

    func addSection(_ name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        update { $0.sections.append(VaultSection(name: clean)) }
    }

    func renameSection(_ id: UUID, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        update { state in
            if let index = state.sections.firstIndex(where: { $0.id == id }) { state.sections[index].name = clean }
        }
    }

    func deleteSection(_ id: UUID) {
        update { state in
            state.sections.removeAll { $0.id == id }
            for index in state.items.indices where state.items[index].section == id {
                state.items[index].section = nil
            }
        }
    }

    func put(_ item: VaultItem) {
        update {
            if let index = $0.items.firstIndex(where: { $0.id == item.id }) { $0.items[index] = item }
            else { $0.items.append(item) }
        }
    }

    func delete(_ id: UUID) { update { $0.items.removeAll { $0.id == id } } }

    func export(password: String, to url: URL) {
        guard let contents, !busy else { return }
        run { try VaultDisk.export(contents, password: password, to: url) } completion: { _ in
            self.message = "Encrypted backup saved."
        }
    }

    func restore(password: String, from url: URL) {
        guard let contents, let key, !busy else { return }
        run {
            let result = try contents.merging(VaultDisk.restore(from: url, password: password))
            try self.storage.save(result, key: key)
            return result
        } completion: { updated in
            self.contents = updated
            self.message = "Encrypted backup restored."
        }
    }

    private func update(_ mutation: (inout VaultContents) -> Void) {
        guard var draft = contents, let key, !busy else { return }
        mutation(&draft)
        let next = draft
        run { try self.storage.save(next, key: key) } completion: { _ in
            self.contents = next
        }
    }

    private func run<T>(_ work: @escaping () throws -> T, completion: @escaping (T) -> Void) {
        let token = generation
        busy = true
        message = nil
        queue.async { [weak self] in
            let result = Result(catching: work)
            DispatchQueue.main.async { [weak self = self] in
                guard let self, self.generation == token else { return }
                self.busy = false
                switch result {
                case .success(let value): completion(value)
                case .failure(let error): self.message = error.localizedDescription
                }
            }
        }
    }
}
