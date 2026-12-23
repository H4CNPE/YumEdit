//
//  PreferenceEditor.swift
//  AppLanguagePoC
//
//  Guarded write test. The caller must opt in; nothing here runs during the
//  read-only discovery. Every write creates a byte-exact backup inside the
//  app's Documents directory first and reads the target back afterwards.
//

import Foundation
import CryptoKit
import CoreFoundation

struct BackupManifest: Codable, Identifiable {
    let id: UUID
    let originalPath: String
    let backupFile: String
    let createdAt: Date
    let route: String
    let requestedLanguage: String
    let sha256: String
    let byteCount: Int
}

struct EditOutcome {
    let success: Bool
    let message: String
    let backupPath: String?
    let readbackVerified: Bool
    let rollbackAttempted: Bool
    let rollbackSucceeded: Bool

    static func failure(_ message: String,
                        backupPath: String? = nil,
                        rollbackAttempted: Bool = false,
                        rollbackSucceeded: Bool = false) -> EditOutcome {
        EditOutcome(success: false, message: message, backupPath: backupPath,
                    readbackVerified: false, rollbackAttempted: rollbackAttempted,
                    rollbackSucceeded: rollbackSucceeded)
    }
}

enum PreferenceEditor {
    static var backupDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("AppLanguageBackups", isDirectory: true)
    }

    private static var isoFormatter: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    static func loadBackups() -> [BackupManifest] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: backupDirectory.path) else { return [] }
        var out: [BackupManifest] = []
        for name in names where name.hasSuffix(".json") {
            let url = backupDirectory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url) else { continue }
            if let manifest = try? JSONDecoder().decode(BackupManifest.self, from: data) {
                out.append(manifest)
            }
        }
        return out.sorted { $0.createdAt > $1.createdAt }
    }

    static func latestBackup(for path: String) -> BackupManifest? {
        loadBackups().first { $0.originalPath == path }
    }

    /// Reads the current AppleLanguages value of a preference file without writing.
    static func currentLanguages(at path: String) -> [String]? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let dict = parsePlist(data) else { return nil }
        return dict["AppleLanguages"] as? [String]
    }

    /// Guarded write test for the reachable global or per-app preference file.
    /// Adds `language` as the first preferred language and keeps the remaining
    /// existing entries as fallbacks. Only AppleLanguages is modified.
    static func applyLanguage(to path: String, language: String, routeLabel: String) -> EditOutcome {
        let fileURL = URL(fileURLWithPath: path)
        guard let original = try? Data(contentsOf: fileURL), !original.isEmpty else {
            return .failure("无法读取 \(path)（没有数据）。请先成功运行只读发现。")
        }
        guard let originalDict = parsePlist(original) else {
            return .failure("\(path) 不是 plist 字典，拒绝写入。")
        }

        let existing = (originalDict["AppleLanguages"] as? [Any])?.compactMap { $0 as? String } ?? []
        var newLanguages = [language]
        for value in existing where value != language && !newLanguages.contains(value) {
            newLanguages.append(value)
        }

        var newDict = originalDict
        newDict["AppleLanguages"] = newLanguages

        guard let newData = try? PropertyListSerialization.data(
            fromPropertyList: newDict, format: .binary, options: 0) else {
            return .failure("无法编码修改后的 plist。")
        }

        // 1. Full backup, stored in app Documents, verified before touching the target.
        let backup: BackupManifest
        do {
            backup = try writeBackup(original, path: path, route: routeLabel, language: language)
        } catch {
            return .failure("备份失败，目标未修改：\(error.localizedDescription)")
        }
        let backupURL = backupDirectory.appendingPathComponent(backup.backupFile)
        guard let backupReadback = try? Data(contentsOf: backupURL),
              backupReadback == original else {
            return .failure("备份读回不一致，目标未修改。")
        }

        // 2. In-place write (keeps the inode, as the existing YumEdit writer does).
        let write = writeInPlace(path: path, data: newData)
        guard write.ok else {
            return .failure("打开/写入失败：\(write.detail)。备份保留在 \(backupURL.path)。")
        }

        // 3. Read back and compare both the requested key and the whole dictionary.
        let verified = verify(path: path, expectedLanguages: newLanguages, expectedDict: newDict)
        if verified {
            let domain = domainForPreferenceFile(fileURL)
            let preferenceSynced = applyThroughPreferences(domain: domain, languages: newLanguages)
            let syncMessage = preferenceSynced
                ? "CFPreferences 已接受并同步该域。"
                : "CFPreferences 未接受外部写入；cfprefsd 可能仍使用旧缓存，请重启设备后再测试。"
            return EditOutcome(
                success: true,
                message: "已写入 AppleLanguages = \(newLanguages.joined(separator: ", ")) 到 \(path)，文件读回校验通过。\(syncMessage) 请完全退出目标 App 或重启设备；仅返回主屏幕通常不会重新加载偏好。",
                backupPath: backupURL.path,
                readbackVerified: true,
                rollbackAttempted: false,
                rollbackSucceeded: false)
        }

        // 4. Read-back mismatch: restore the original bytes and verify the rollback.
        let rollback = writeInPlace(path: path, data: original)
        let rollbackVerified: Bool
        if rollback.ok, let current = try? Data(contentsOf: fileURL) {
            rollbackVerified = current == original
        } else {
            rollbackVerified = false
        }
        let message = rollbackVerified
            ? "写入后读回校验失败；已恢复原字节并校验。备份：\(backupURL.path)"
            : "读回校验失败且回滚也失败。不要重启，请手动从 \(backupURL.path) 恢复。\(rollback.detail)"
        return EditOutcome(
            success: false,
            message: message,
            backupPath: backupURL.path,
            readbackVerified: false,
            rollbackAttempted: true,
            rollbackSucceeded: rollbackVerified)
    }

    /// Restores the newest backup for `path` and verifies the bytes afterwards.
    static func restoreLatest(for path: String) -> EditOutcome {
        guard let manifest = latestBackup(for: path) else {
            return .failure("找不到 \(path) 的备份。")
        }
        let backupURL = backupDirectory.appendingPathComponent(manifest.backupFile)
        guard let original = try? Data(contentsOf: backupURL) else {
            return .failure("备份文件 \(backupURL.path) 不可读。")
        }
        guard let currentData = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return .failure("无法读取当前目标 \(path)。")
        }
        guard let currentDict = parsePlist(currentData) else {
            return .failure("当前目标不是 plist 字典，拒绝覆盖恢复。")
        }
        _ = currentDict

        let write = writeInPlace(path: path, data: original)
        guard write.ok else {
            return .failure("恢复时打开/写入失败：\(write.detail)。备份：\(backupURL.path)")
        }
        let readback = (try? Data(contentsOf: URL(fileURLWithPath: path)))
        if readback == original {
            return EditOutcome(
                success: true,
                message: "已从 \(backupURL.path) 恢复 \(path)，字节读回校验通过。",
                backupPath: backupURL.path,
                readbackVerified: true,
                rollbackAttempted: false,
                rollbackSucceeded: false)
        }
        return .failure("恢复写入完成，但读回与备份不一致。备份：\(backupURL.path)")
    }

    private static func domainForPreferenceFile(_ fileURL: URL) -> String {
        if fileURL.lastPathComponent == ".GlobalPreferences.plist" {
            return ".GlobalPreferences"
        }
        return fileURL.deletingPathExtension().lastPathComponent
    }

    /// Best-effort attempt to update cfprefsd's view of another domain after the
    /// direct file write. Some systems reject external-domain CFPreferences
    /// writes from a sandboxed process; the caller reports the result.
    private static func applyThroughPreferences(domain: String, languages: [String]) -> Bool {
        let key = "AppleLanguages" as CFString
        let domainRef = domain as CFString
        CFPreferencesSetValue(key, languages as CFArray, domainRef,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let synchronized = CFPreferencesSynchronize(domainRef,
                                                    kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let readBack = CFPreferencesCopyValue(key, domainRef,
                                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        return synchronized && readBack == languages
    }

    // MARK: - PList helpers

    private static func parsePlist(_ data: Data) -> [String: Any]? {
        guard let object = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil) else { return nil }
        return object as? [String: Any]
    }

    private static func verify(path: String,
                               expectedLanguages: [String],
                               expectedDict: [String: Any]) -> Bool {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let readback = parsePlist(data) else { return false }
        let languages = readback["AppleLanguages"] as? [String]
        let sameLanguages = languages == expectedLanguages
        let sameDictionary = NSDictionary(dictionary: readback)
            .isEqual(to: expectedDict)
        return sameLanguages && sameDictionary
    }

    // MARK: - POSIX in-place write

    private static func writeInPlace(path: String, data: Data) -> (ok: Bool, detail: String) {
        let fd = open(path, O_WRONLY | O_TRUNC)
        guard fd >= 0 else {
            return (false, "open errno=\(errno) (\(String(cString: strerror(errno))))")
        }
        var ok = true
        var detail = "ok"
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let base = buffer.baseAddress else { return }
            var written = 0
            while written < buffer.count {
                let result = write(fd, base.advanced(by: written), buffer.count - written)
                if result < 0 {
                    if errno == EINTR { continue }
                    ok = false
                    detail = "write errno=\(errno) (\(String(cString: strerror(errno)))) after \(written) bytes"
                    break
                }
                written += result
            }
            if ok && fsync(fd) != 0 {
                ok = false
                detail = "fsync errno=\(errno) (\(String(cString: strerror(errno))))"
            }
        }
        close(fd)
        return (ok, detail)
    }

    private static func writeBackup(_ data: Data,
                                    path: String,
                                    route: String,
                                    language: String) throws -> BackupManifest {
        let fm = FileManager.default
        try fm.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let id = UUID()
        let stamp = isoFormatter.string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let file = "backup-\(stamp)-\(id.uuidString.prefix(8)).plist"
        let backupURL = backupDirectory.appendingPathComponent(file)
        try data.write(to: backupURL, options: .atomic)

        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let manifest = BackupManifest(
            id: id,
            originalPath: path,
            backupFile: file,
            createdAt: Date(),
            route: route,
            requestedLanguage: language,
            sha256: digest,
            byteCount: data.count)
        let manifestURL = backupDirectory.appendingPathComponent(id.uuidString + ".json")
        try JSONEncoder().encode(manifest).write(to: manifestURL, options: .atomic)
        return manifest
    }
}
