//
//  DictationScanner.swift
//  AppLanguagePoC
//
//  Read-only dictation diagnostic. Acquires sandbox extensions with
//  Splork(hotd0g) or worse_query, then reads bounded metadata, asset bundle
//  listings, version-like strings and recent log tails. It never writes,
//  deletes, renames or changes permissions on any system file or preference.
//  The only files written are report/snapshot files inside this app's Documents.
//

import Foundation
import Darwin

// MARK: - Report model

struct DictationIdentityField: Codable, Identifiable {
    let name: String
    let value: String?
    let source: String
    let detail: String?

    var id: String { name }
}

struct DictationGrant: Codable, Identifiable {
    let target: String
    let ok: Bool
    let detail: String

    var id: String { target }
}

struct DictationPathMatch: Codable, Identifiable {
    let path: String
    let name: String
    let isDirectory: Bool
    let size: Int
    let modified: Date?
    let matchedTerms: [String]

    var id: String { path }
}

struct DictationBundle: Codable, Identifiable {
    let path: String
    let name: String
    let size: Int
    let modified: Date?
    let directChildren: Int
    let directSize: Int
    let childBundles: [String]

    var id: String { path }
}

struct DictationVersionFinding: Codable, Identifiable {
    let path: String
    let match: String
    let context: String
    let kind: String

    var id: String { path + "|" + match + "|" + kind }
}

struct DictationFileEntry: Codable, Identifiable {
    let path: String
    let size: Int
    let modified: Date?
    let kind: String

    var id: String { path }
}

struct DictationLogPreview: Codable, Identifiable {
    let path: String
    let size: Int
    let modified: Date?
    let preview: String
    let truncated: Bool

    var id: String { path }
}

struct DictationStats: Codable {
    let nodesVisited: Int
    let directoriesRead: Int
    let unreadableDirectories: Int
    let depthSkips: Int
    let nodeLimitSkips: Int
    let pathMatchesTruncated: Int
    let bundlesTruncated: Int
    let metadataFilesScanned: Int
    let metadataFilesSkippedSize: Int
    let metadataFilesSkippedLimit: Int
    let metadataUnreadable: Int
    let versionFindingsTruncated: Int
    let pathMatchCount: Int
    let bundleCount: Int
    let versionFindingCount: Int
    let mobileAssetFileCount: Int
    let logCandidateCount: Int
    let logPreviewCount: Int
    let durationSeconds: Double
    let timedOut: Bool
}

struct DictationReport: Codable {
    let schemaVersion: Int
    let generatedAt: Date
    let appVersion: String
    let appBuild: String
    let route: String
    let osVersion: String
    let osBuild: String
    let hwMachine: String
    let identity: [DictationIdentityField]
    let identityNotes: [String]
    let grants: [DictationGrant]
    let pathMatches: [DictationPathMatch]
    let bundles: [DictationBundle]
    let versionFindings: [DictationVersionFinding]
    let mobileAssetFiles: [DictationFileEntry]
    let logPreviews: [DictationLogPreview]
    let stats: DictationStats
    let bounds: [String]
    let notes: [String]
}

struct SnapshotComparison {
    let previousDate: Date
    let addedVersionStrings: [String]
    let removedVersionStrings: [String]
    let addedBundleNames: [String]
    let removedBundleNames: [String]
    let identityChanges: [String]
    let pathMatchDelta: Int
    let bundleDelta: Int
    let versionFindingDelta: Int
}

// MARK: - Scanner

enum DictationScanner {
    private static let libraryRoot = "/private/var/mobile/Library"
    private static let appGroupRoot = "/private/var/mobile/Containers/Shared/AppGroup"
    private static let systemGroupRoot = "/private/var/containers/Shared/SystemGroup"
    private static let mobileAssetRoot = "/private/var/MobileAsset"
    private static let mobileAssetAssetsV2 = "/private/var/MobileAsset/AssetsV2"
    private static let mobileAssetCaches = "/private/var/mobile/Library/Caches/com.apple.MobileAsset"
    private static let mobileGestaltCacheDirectory =
        "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches"
    private static let mobileGestaltCachePath =
        "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist"

    /// Every target gets an explicit grant result. Walking is bounded separately.
    static let grantTargets: [String] = [
        libraryRoot,
        "/private/var/mobile/Library/Caches",
        "/private/var/mobile/Library/Preferences",
        appGroupRoot,
        systemGroupRoot,
        mobileAssetRoot,
        mobileAssetAssetsV2,
    ]

    struct WalkRoot {
        let path: String
        let maxDepth: Int
    }

    /// Deeper roots are only walked when a shallower successful walk did not
    /// already cover them (for example Library covers its Caches subtree).
    static let walkRoots: [WalkRoot] = [
        WalkRoot(path: systemGroupRoot, maxDepth: 8),
        WalkRoot(path: mobileAssetRoot, maxDepth: 10),
        WalkRoot(path: mobileAssetAssetsV2, maxDepth: 9),
        WalkRoot(path: "/private/var/mobile/Library/Caches", maxDepth: 7),
        WalkRoot(path: libraryRoot, maxDepth: 5),
        WalkRoot(path: "/private/var/mobile/Library/Preferences", maxDepth: 3),
        WalkRoot(path: appGroupRoot, maxDepth: 5),
        WalkRoot(path: mobileAssetCaches, maxDepth: 6),
    ]

    // Limits. Recorded in every report so a "not found" can be read with its bounds.
    static let maxNodes = 120_000
    static let maxPathMatches = 600
    static let maxBundles = 500
    static let maxVersionFindings = 800
    static let maxMobileAssetFiles = 300
    static let maxLogCandidates = 300
    static let maxLogPreviews = 8
    static let maxLogPreviewBytes = 8 * 1024
    static let maxMetadataFiles = 600
    static let maxMetadataFileBytes = 2 * 1024 * 1024
    static let maxIdentityPlistBytes = 16 * 1024 * 1024
    static let maxFindingsPerFile = 24
    static let scanTimeLimit: TimeInterval = 150

    static let matchKeywords: [String] = [
        "speech", "siri", "assistant", "dictation", "asr", "voice",
        "mobileasset", "hammer", "quasar", "e5rt", "espresso", "corespeech"
    ]
    static let logKeywords: [String] = [
        "speech", "siri", "assistant", "dictation", "asr", "voice",
        "corespeech", "coreaudio", "hammer", "quasar", "e5rt", "espresso"
    ]
    static let metadataExtensions: Set<String> = [
        "plist", "json", "xml", "txt", "strings", "db", "sqlite", "sqlite3", "db-wal", "db-shm", "log", "ips"
    ]

    static let versionRegex = try! NSRegularExpression(
        pattern: #"\d{4}\.\d{5}\.\d{5}\.\d+\.\d+"#, options: [])

    static let bounds: [String] = [
        "每个根目录的递归深度限制为 3–10 层。",
        "最多访问 \(maxNodes) 个条目。",
        "最多读取 \(maxMetadataFiles) 个元数据文件，每个不超过 \(maxMetadataFileBytes / (1024 * 1024)) MB。",
        "版本字符串最多 \(maxVersionFindings) 条；路径匹配最多 \(maxPathMatches) 条；bundle 最多 \(maxBundles) 个。",
        "日志预览：最新 \(maxLogPreviews) 个候选，每个取末尾 \(maxLogPreviewBytes / 1024) KB。",
        "总时间上限 \(Int(scanTimeLimit)) 秒；达到限制会在报告中注明。",
    ]

    // MARK: - Entry point

    static func scan(route: RouteChoice, progress: @escaping @Sendable (String) -> Void) -> DictationReport {
        let started = Date()
        let state = ScanState(progress: progress, deadline: started.addingTimeInterval(scanTimeLimit))

        progress("正在获取 Splork 访问权限…")
        var grants: [DictationGrant] = []
        for target in grantTargets {
            if state.shouldStop() { break }
            let result: ALGrantResult?
            if route == .splork && !target.hasPrefix("/private/var/mobile/") {
                result = ALAcquireSplorkArbitrary(target)
            } else {
                result = ALAcquireAccess(route.alRoute, target)
            }
            let ok = result?.ok ?? false
            let detail = result?.detail ?? "no result"
            let direct = directAccessSummary(target)
            grants.append(DictationGrant(target: target, ok: ok, detail: "\(detail) \(direct)"))
            progress("授权 \(ok ? "成功" : "失败")：\(target)")
        }

        progress("正在读取 MobileGestalt 身份…")
        let identityResult = collectIdentity()

        progress("正在扫描可读根目录…")
        var covered: [WalkRoot] = []
        for root in walkRoots {
            if state.timedOut { break }
            if let source = coverageSource(for: root, in: covered) {
                state.notes.append("Walk skipped: \(root.path) covered by \(source)")
                continue
            }
            let walked = walkRoot(root, state: state)
            if walked {
                covered.append(root)
            }
        }

        progress("正在收集日志预览（不写系统文件）…")
        let logPreviews = collectLogPreviews(state: state)

        let finished = Date()
        let info = Bundle.main.infoDictionary
        let appVersion = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let appBuild = info?["CFBundleVersion"] as? String ?? "unknown"
        let hwMachine = sysctlString("hw.machine") ?? "unknown"

        let stats = DictationStats(
            nodesVisited: state.nodesVisited,
            directoriesRead: state.directoriesRead,
            unreadableDirectories: state.unreadableDirectories,
            depthSkips: state.depthSkips,
            nodeLimitSkips: state.nodeLimitSkips,
            pathMatchesTruncated: state.pathMatchesTruncated,
            bundlesTruncated: state.bundlesTruncated,
            metadataFilesScanned: state.metadataFilesScanned,
            metadataFilesSkippedSize: state.metadataFilesSkippedSize,
            metadataFilesSkippedLimit: state.metadataFilesSkippedLimit,
            metadataUnreadable: state.metadataUnreadable,
            versionFindingsTruncated: state.versionFindingsTruncated,
            pathMatchCount: state.pathMatches.count,
            bundleCount: state.bundles.count,
            versionFindingCount: state.versionFindings.count,
            mobileAssetFileCount: state.mobileAssetFiles.count,
            logCandidateCount: state.logCandidates.count,
            logPreviewCount: logPreviews.count,
            durationSeconds: finished.timeIntervalSince(started),
            timedOut: state.timedOut)

        return DictationReport(
            schemaVersion: 1,
            generatedAt: finished,
            appVersion: appVersion,
            appBuild: appBuild,
            route: route.label,
            osVersion: ALOperatingSystemVersionString(),
            osBuild: ALOperatingSystemBuildString(),
            hwMachine: hwMachine,
            identity: identityResult.fields,
            identityNotes: identityResult.notes,
            grants: grants,
            pathMatches: state.pathMatches,
            bundles: state.bundles,
            versionFindings: state.versionFindings,
            mobileAssetFiles: state.mobileAssetFiles,
            logPreviews: logPreviews,
            stats: stats,
            bounds: bounds,
            notes: state.notes)
    }

    // MARK: - Walking

    private static func coverageSource(for root: WalkRoot, in covered: [WalkRoot]) -> String? {
        for parent in covered {
            guard root.path == parent.path || root.path.hasPrefix(parent.path + "/") else { continue }
            let relative = root.path.dropFirst(parent.path.count)
                .split(separator: "/").count
            if parent.maxDepth - relative >= root.maxDepth {
                return parent.path
            }
        }
        return nil
    }

    @discardableResult
    private static func walkRoot(_ root: WalkRoot, state: ScanState) -> Bool {
        guard let info = lstatPath(root.path), info.isDir else {
            state.unreadableDirectories += 1
            state.notes.append("Root is not a readable directory: \(root.path)")
            return false
        }
        state.progress("正在遍历 \(root.path)")
        walkDirectory(root.path, depth: 0, maxDepth: root.maxDepth, state: state)
        return true
    }

    private static func walkDirectory(_ path: String, depth: Int, maxDepth: Int, state: ScanState) {
        if state.shouldStop() { return }
        state.directoriesRead += 1
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else {
            state.unreadableDirectories += 1
            return
        }
        for name in names {
            if state.shouldStop() { return }
            if state.nodesVisited >= maxNodes {
                state.nodeLimitSkips += 1
                state.notes.append("Entry limit \(maxNodes) reached; remaining entries skipped.")
                return
            }
            state.nodesVisited += 1
            if state.nodesVisited % 2_000 == 0 {
                state.progress("已访问 \(state.nodesVisited) 个条目…")
            }

            let child = path == "/" ? "/" + name : path + "/" + name
            guard let info = lstatPath(child) else { continue }
            consider(child, name: name, info: info, state: state)

            if info.isDir {
                if depth >= maxDepth {
                    state.depthSkips += 1
                    continue
                }
                walkDirectory(child, depth: depth + 1, maxDepth: maxDepth, state: state)
            }
        }
    }

    private static func consider(_ path: String, name: String, info: EntryInfo, state: ScanState) {
        let lowerPath = path.lowercased()
        let lowerName = name.lowercased()
        var terms: [String] = []
        for keyword in matchKeywords where lowerPath.contains(keyword) {
            terms.append(keyword)
        }
        let isBundle = info.isDir && lowerName.hasSuffix(".bundle")
        if isBundle {
            terms.append("*.bundle")
            if isHNumberedBundle(name) { terms.append("H*.bundle") }
        }
        if !terms.isEmpty {
            state.addPathMatch(path: path, name: name, info: info, terms: terms)
        }

        if isBundle {
            state.addBundle(path: path, name: name, info: info)
        }

        guard !info.isDir, !info.isLink else { return }

        let ext = (name as NSString).pathExtension.lowercased()
        if let kind = mobileAssetKind(path: path, name: name, ext: ext) {
            state.addMobileAssetFile(DictationFileEntry(
                path: path, size: info.size, modified: info.modified, kind: kind))
        }

        if !terms.isEmpty && (ext == "log" || ext == "ips") {
            state.addLogCandidate(path: path, size: info.size, modified: info.modified)
        } else if ext == "log" || ext == "ips" {
            for keyword in logKeywords where lowerPath.contains(keyword) {
                state.addLogCandidate(path: path, size: info.size, modified: info.modified)
                break
            }
        }

        let interesting = !terms.isEmpty || lowerPath.contains(".bundle")
            || lowerPath.contains("mobileasset") || lowerPath.contains("uaf")
        if interesting && metadataExtensions.contains(ext) {
            scanMetadata(path: path, ext: ext, info: info, state: state)
        }
    }

    private static func isHNumberedBundle(_ name: String) -> Bool {
        let lower = name.lowercased()
        guard lower.hasSuffix(".bundle") else { return false }
        let stem = String(name.dropLast(".bundle".count))
        guard stem.first == "H" || stem.first == "h" else { return false }
        let digits = stem.dropFirst()
        return !digits.isEmpty && digits.allSatisfy { $0.isNumber }
    }

    private static func mobileAssetKind(path: String, name: String, ext: String) -> String? {
        let lower = path.lowercased()
        let isMetadata = metadataExtensions.contains(ext)
        if lower.contains("mobileasset") {
            return isMetadata ? "mobileasset-\(ext)" : nil
        }
        if lower.contains("/uaf") || lower.contains("uaf_") || lower.contains("uaf-") {
            return isMetadata ? "uaf-\(ext)" : nil
        }
        if ["db", "sqlite", "sqlite3", "db-wal", "db-shm"].contains(ext) {
            let related = ["asset", "speech", "siri", "assistant", "voice", "asr"]
            if related.contains(where: { lower.contains($0) }) {
                return "related-\(ext)"
            }
        }
        return nil
    }

    // MARK: - Metadata scanning

    private static func scanMetadata(path: String, ext: String, info: EntryInfo, state: ScanState) {
        guard state.metadataFilesScanned < maxMetadataFiles else {
            state.metadataFilesSkippedLimit += 1
            return
        }
        guard info.size > 0 else { return }
        guard info.size <= maxMetadataFileBytes else {
            state.metadataFilesSkippedSize += 1
            return
        }
        guard let data = readPrefix(path, maxBytes: maxMetadataFileBytes) else {
            state.metadataUnreadable += 1
            return
        }
        state.metadataFilesScanned += 1
        if state.metadataFilesScanned % 25 == 0 {
            state.progress("已读取 \(state.metadataFilesScanned) 个元数据文件…")
        }

        if ext == "plist" || ext == "strings" {
            if let object = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil) {
                scanStructured(object, path: path, keyPath: "", depth: 0, state: state)
                return
            }
        }
        if ext == "json" {
            if let object = try? JSONSerialization.jsonObject(with: data, options: []) {
                scanStructured(object, path: path, keyPath: "", depth: 0, state: state)
                return
            }
        }
        scanRawText(data, path: path, state: state)
    }

    private static func scanStructured(_ value: Any, path: String, keyPath: String,
                                       depth: Int, state: ScanState) {
        if state.shouldStop() { return }
        guard depth <= 6 else { return }

        if let dictionary = value as? [String: Any] {
            for (key, nested) in dictionary {
                if state.timedOut { return }
                let childPath = keyPath.isEmpty ? key : keyPath + "." + key
                scanStructured(nested, path: path, keyPath: childPath, depth: depth + 1, state: state)
            }
            return
        }
        if let array = value as? [Any] {
            for (index, nested) in array.prefix(200).enumerated() {
                if state.timedOut { return }
                scanStructured(nested, path: path, keyPath: keyPath + "[\(index)]",
                               depth: depth + 1, state: state)
            }
            return
        }
        guard let text = scalarString(value), !text.isEmpty else { return }
        let matches = matchStrings(in: text)
        guard !matches.isEmpty else { return }
        let context = sanitizeLine("\(keyPath) = \(text)", limit: 300)
        for match in matches {
            state.addVersionFinding(DictationVersionFinding(
                path: path, match: match.text, context: context, kind: match.kind))
        }
    }

    private static func scanRawText(_ data: Data, path: String, state: ScanState) {
        if state.shouldStop() { return }
        let text = decode(data)
        let ns = text as NSString
        guard ns.length > 0 else { return }
        let full = NSRange(location: 0, length: ns.length)
        let versionMatches = versionRegex.matches(in: text, options: [], range: full)

        var consumed: [NSRange] = []
        var emitted = 0
        for match in versionMatches.prefix(12) {
            consumed.append(match.range)
            emitted += 1
            let matched = ns.substring(with: match.range)
            state.addVersionFinding(DictationVersionFinding(
                path: path, match: matched,
                context: context(in: ns, around: match.range), kind: "version-pattern"))
            if emitted >= maxFindingsPerFile { break }
        }

        var search = NSRange(location: 0, length: ns.length)
        while emitted < maxFindingsPerFile {
            let found = ns.range(of: "81816", options: [], range: search)
            if found.location == NSNotFound { break }
            let end = found.location + found.length
            let insideVersion = consumed.contains {
                found.location >= $0.location && end <= $0.location + $0.length
            }
            if !insideVersion {
                state.addVersionFinding(DictationVersionFinding(
                    path: path, match: "81816",
                    context: context(in: ns, around: found), kind: "literal-81816"))
                emitted += 1
            }
            let next = end
            if next >= ns.length { break }
            search = NSRange(location: next, length: ns.length - next)
        }
    }

    private static func matchStrings(in text: String) -> [(text: String, kind: String)] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let regexMatches = versionRegex.matches(in: text, options: [], range: full)
        var out: [(String, String)] = []
        var consumed: [NSRange] = []
        for match in regexMatches.prefix(6) {
            consumed.append(match.range)
            out.append((ns.substring(with: match.range), "version-pattern"))
        }
        var literalRanges: [NSRange] = []
        var search = full
        while out.count < maxFindingsPerFile {
            let found = ns.range(of: "81816", options: [], range: search)
            if found.location == NSNotFound { break }
            let end = found.location + found.length
            let inside = consumed.contains {
                found.location >= $0.location && end <= $0.location + $0.length
            }
            if !inside { literalRanges.append(found) }
            if end >= ns.length { break }
            search = NSRange(location: end, length: ns.length - end)
        }
        for _ in literalRanges {
            if out.count >= maxFindingsPerFile { break }
            out.append(("81816", "literal-81816"))
        }
        return out
    }

    private static func scalarString(_ value: Any) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    // MARK: - Identity

    private struct IdentitySpec {
        let name: String
        let key: String
        let isInteger: Bool
    }

    private static let identitySpecs: [IdentitySpec] = [
        IdentitySpec(name: "ProductType", key: "h9jDsbgj7xIVeIQ8S3/X3Q", isInteger: false),
        IdentitySpec(name: "Board", key: "oYicEKzVTz4/CxxE05pEgQ", isInteger: false),
        IdentitySpec(name: "CPU", key: "5pYKlGnYYBzGvAlIU8RjEQ", isInteger: false),
        IdentitySpec(name: "Audio Product", key: "+1TeoctsaQC55zwHZ6MESg", isInteger: false),
        IdentitySpec(name: "Sales region", key: "h63QSdBCiT/z0WU6rdQv6Q", isInteger: false),
        IdentitySpec(name: "Region", key: "yK+xavymRGZ3xWc1tb8XDg", isInteger: false),
        IdentitySpec(name: "Regulatory model", key: "97JDvERpVwO+GHtthIh7hA", isInteger: false),
        IdentitySpec(name: "SiriMode", key: "a3n5T9sFtlyQ74NEp9ESxg", isInteger: true),
        IdentitySpec(name: "Generative capability", key: "A62OafQ85EJAiiqKn4agtg", isInteger: true),
    ]

    private static func collectIdentity() -> (fields: [DictationIdentityField], notes: [String]) {
        var notes: [String] = []
        var cacheExtra: [String: Any]?
        var cacheState = "unreadable"

        if let info = lstatPath(mobileGestaltCachePath) {
            if info.size <= 0 {
                cacheState = "empty"
            } else if info.size > maxIdentityPlistBytes {
                cacheState = "too large (\(info.size) B)"
                notes.append("MobileGestalt cache skipped: \(cacheState)")
            } else if let data = readPrefix(mobileGestaltCachePath, maxBytes: maxIdentityPlistBytes) {
                if let object = try? PropertyListSerialization.propertyList(
                    from: data, options: [], format: nil),
                   let root = object as? [String: Any],
                   let extra = root["CacheExtra"] as? [String: Any] {
                    cacheExtra = extra
                    cacheState = "readable"
                    notes.append("MobileGestalt cache: \(mobileGestaltCachePath) (CacheExtra keys=\(extra.count))")
                } else {
                    cacheState = "plist decode failed"
                    notes.append("MobileGestalt cache could not be decoded: \(mobileGestaltCachePath)")
                }
            } else {
                notes.append("MobileGestalt cache open/read failed: \(mobileGestaltCachePath)")
            }
        } else {
            notes.append("MobileGestalt cache not lstat-able: \(mobileGestaltCachePath)")
        }

        notes.append("不查询 MobileGestalt 私有 API：0.2.0 中 MGGetSInt32Answer 对哈希键触发崩溃；现仅读缓存以避免该崩溃。")

        var fields: [DictationIdentityField] = []
        for spec in identitySpecs {
            let cacheValue = cacheExtra?[spec.key].flatMap(scalarString)
            let value = cacheValue
            let source = cacheValue != nil
                ? "MobileGestalt cache CacheExtra[\(spec.key)]"
                : "unavailable"
            var detail: String?
            if value == nil {
                detail = cacheState == "readable"
                    ? "Key absent in cache; API fallback disabled"
                    : "Cache \(cacheState); API fallback disabled"
            }
            fields.append(DictationIdentityField(
                name: spec.name, value: value, source: source, detail: detail))
        }
        return (fields, notes)
    }

    // MARK: - Logs

    private static func collectLogPreviews(state: ScanState) -> [DictationLogPreview] {
        let sorted = state.logCandidates.sorted {
            ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast)
        }
        var previews: [DictationLogPreview] = []
        for candidate in sorted.prefix(maxLogPreviews) {
            if state.timedOut { break }
            guard let tail = readTail(candidate.path, maxBytes: maxLogPreviewBytes) else { continue }
            let text = previewString(decode(tail.data), limit: maxLogPreviewBytes)
            previews.append(DictationLogPreview(
                path: candidate.path, size: candidate.size, modified: candidate.modified,
                preview: text, truncated: tail.truncated))
        }
        return previews
    }

    // MARK: - Small helpers

    private struct EntryInfo {
        let isDir: Bool
        let isLink: Bool
        let size: Int
        let modified: Date?
    }

    private static func directAccessSummary(_ path: String) -> String {
        let exists = lstatPath(path) != nil
        let readable = access(path, R_OK) == 0
        let listable = access(path, R_OK | X_OK) == 0
        return "direct[stat=\(exists) read=\(readable) list=\(listable)]"
    }

    private static func lstatPath(_ path: String) -> EntryInfo? {
        var st = stat()
        let result = path.withCString { lstat($0, &st) }
        guard result == 0 else { return nil }
        let mode = Int(st.st_mode)
        return EntryInfo(
            isDir: (mode & Int(S_IFMT)) == Int(S_IFDIR),
            isLink: (mode & Int(S_IFMT)) == Int(S_IFLNK),
            size: st.st_size > 0 ? Int(st.st_size) : 0,
            modified: Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)))
    }

    private static func readPrefix(_ path: String, maxBytes: Int) -> Data? {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: min(maxBytes, 64 * 1024))
        var remaining = maxBytes
        while remaining > 0 {
            let want = min(remaining, buffer.count)
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, want) }
            if count <= 0 { break }
            data.append(contentsOf: buffer[0..<count])
            remaining -= count
        }
        return data
    }

    private static func readTail(_ path: String, maxBytes: Int) -> (data: Data, truncated: Bool)? {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0 else { return nil }
        let size = st.st_size > 0 ? Int(st.st_size) : 0
        let start = max(0, size - maxBytes)
        guard lseek(fd, off_t(start), SEEK_SET) >= 0 else { return nil }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: min(maxBytes, 16 * 1024))
        var remaining = maxBytes
        while remaining > 0 {
            let want = min(remaining, buffer.count)
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, want) }
            if count <= 0 { break }
            data.append(contentsOf: buffer[0..<count])
            remaining -= count
        }
        return (data, size > maxBytes)
    }

    private static func decode(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func context(in ns: NSString, around range: NSRange) -> String {
        let start = max(0, range.location - 100)
        let end = min(ns.length, range.location + range.length + 100)
        let snippet = ns.substring(with: NSRange(location: start, length: end - start))
        return sanitizeLine(snippet, limit: 260)
    }

    private static func sanitizeLine(_ input: String, limit: Int) -> String {
        var string = ""
        for scalar in input.unicodeScalars {
            if scalar.value == 0x0A || scalar.value == 0x0D || scalar.value == 0x09 {
                string.unicodeScalars.append(" ")
            } else if scalar.value < 0x20 || scalar.value == 0x7F {
                string.unicodeScalars.append(" ")
            } else {
                string.unicodeScalars.append(scalar)
            }
        }
        while string.contains("  ") { string = string.replacingOccurrences(of: "  ", with: " ") }
        if string.count > limit {
            string = String(string.prefix(limit)) + "…"
        }
        return string
    }

    private static func previewString(_ input: String, limit: Int) -> String {
        var string = ""
        for scalar in input.unicodeScalars {
            if scalar.value == 0x0A || scalar.value == 0x09 {
                string.unicodeScalars.append(scalar)
            } else if scalar.value < 0x20 || scalar.value == 0x7F {
                string.unicodeScalars.append(" ")
            } else {
                string.unicodeScalars.append(scalar)
            }
        }
        if string.count > limit {
            string = String(string.prefix(limit)) + "\n…"
        }
        return string
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        let first = name.withCString { sysctlbyname($0, nil, &size, nil, 0) }
        guard first == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        let second = name.withCString { sysctlbyname($0, &buffer, &size, nil, 0) }
        guard second == 0 else { return nil }
        return String(cString: buffer)
    }

    // MARK: - Scan state

    private final class ScanState {
        let progress: @Sendable (String) -> Void
        let deadline: Date
        var timedOut = false

        var nodesVisited = 0
        var directoriesRead = 0
        var unreadableDirectories = 0
        var depthSkips = 0
        var nodeLimitSkips = 0
        var pathMatchesTruncated = 0
        var bundlesTruncated = 0
        var versionFindingsTruncated = 0
        var metadataFilesScanned = 0
        var metadataFilesSkippedSize = 0
        var metadataFilesSkippedLimit = 0
        var metadataUnreadable = 0

        var pathMatches: [DictationPathMatch] = []
        var bundles: [DictationBundle] = []
        var versionFindings: [DictationVersionFinding] = []
        var mobileAssetFiles: [DictationFileEntry] = []
        var logCandidates: [(path: String, size: Int, modified: Date?)] = []
        var notes: [String] = []

        private var seenMatches = Set<String>()
        private var seenBundles = Set<String>()
        private var seenFindings = Set<String>()
        private var seenMobileAsset = Set<String>()
        private var seenLogs = Set<String>()
        private var termCounts: [String: Int] = [:]

        init(progress: @escaping @Sendable (String) -> Void, deadline: Date) {
            self.progress = progress
            self.deadline = deadline
        }

        func shouldStop() -> Bool {
            if timedOut { return true }
            if Date() >= deadline {
                timedOut = true
                notes.append("Wall-clock limit reached; remaining work was skipped.")
                return true
            }
            return false
        }

        func addPathMatch(path: String, name: String, info: EntryInfo, terms: [String]) {
            guard !seenMatches.contains(path) else { return }
            guard pathMatches.count < maxPathMatches else {
                pathMatchesTruncated += 1
                return
            }
            // Every keyword has its own budget so a broad term such as
            // "mobileasset" cannot consume the whole match list and hide a
            // specific "corespeech" or "H18.bundle" hit.
            let accepted = terms.filter { term in
                let budget = (term == "*.bundle" || term == "H*.bundle") ? 200 : 120
                return (termCounts[term] ?? 0) < budget
            }
            guard !accepted.isEmpty else {
                pathMatchesTruncated += 1
                return
            }
            for term in accepted { termCounts[term] = (termCounts[term] ?? 0) + 1 }
            seenMatches.insert(path)
            pathMatches.append(DictationPathMatch(
                path: path, name: name, isDirectory: info.isDir, size: info.size,
                modified: info.modified, matchedTerms: accepted))
        }

        func addBundle(path: String, name: String, info: EntryInfo) {
            guard !seenBundles.contains(path) else { return }
            guard bundles.count < maxBundles else {
                bundlesTruncated += 1
                return
            }
            seenBundles.insert(path)
            var directChildren = 0
            var directSize = 0
            var childBundles: [String] = []
            if let names = try? FileManager.default.contentsOfDirectory(atPath: path) {
                directChildren = names.count
                for child in names {
                    if child.lowercased().hasSuffix(".bundle") {
                        childBundles.append(child)
                    }
                    if let childInfo = lstatPath(path + "/" + child), !childInfo.isDir {
                        directSize += childInfo.size
                    }
                }
            }
            bundles.append(DictationBundle(
                path: path, name: name, size: info.size, modified: info.modified,
                directChildren: directChildren, directSize: directSize,
                childBundles: childBundles.sorted()))
        }

        func addVersionFinding(_ finding: DictationVersionFinding) {
            guard versionFindings.count < maxVersionFindings else {
                versionFindingsTruncated += 1
                return
            }
            let key = finding.path + "|" + finding.match + "|" + finding.context
            guard !seenFindings.contains(key) else { return }
            seenFindings.insert(key)
            versionFindings.append(finding)
        }

        func addMobileAssetFile(_ entry: DictationFileEntry) {
            guard !seenMobileAsset.contains(entry.path) else { return }
            guard mobileAssetFiles.count < maxMobileAssetFiles else { return }
            seenMobileAsset.insert(entry.path)
            mobileAssetFiles.append(entry)
        }

        func addLogCandidate(path: String, size: Int, modified: Date?) {
            guard !seenLogs.contains(path) else { return }
            guard logCandidates.count < maxLogCandidates else { return }
            seenLogs.insert(path)
            logCandidates.append((path, size, modified))
        }
    }
}

// MARK: - Reports and snapshots

enum DictationStore {
    static var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DictationScans", isDirectory: true)
    }

    private static var stampFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func snapshotURLs() -> [URL] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return [] }
        return names
            .filter { $0.hasPrefix("DictationScan-") && $0.hasSuffix(".json") }
            .sorted(by: >)
            .map { directory.appendingPathComponent($0) }
    }

    static func load(_ url: URL) -> DictationReport? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(DictationReport.self, from: data)
    }

    private static func latestPair() -> (latest: DictationReport, previous: DictationReport?)? {
        let urls = snapshotURLs()
        guard let latestURL = urls.first, let latest = load(latestURL) else { return nil }
        let previous = urls.dropFirst().first.flatMap(load)
        return (latest, previous)
    }

    static func loadLatest() -> (report: DictationReport, jsonURL: URL, textURL: URL,
                                 comparison: SnapshotComparison?, previousDate: Date?)? {
        let urls = snapshotURLs()
        guard let url = urls.first, let report = load(url) else { return nil }
        let previous = urls.dropFirst().first.flatMap(load)
        let comparison = previous.map { compare(current: report, previous: $0) }
        return (report, url, url.deletingPathExtension().appendingPathExtension("txt"),
                comparison, previous?.generatedAt)
    }

    /// Saves the report as timestamped JSON and text inside Documents. Returns the
    /// new URLs and a comparison with the snapshot that existed before this run.
    static func save(_ report: DictationReport) -> (jsonURL: URL?, textURL: URL?,
                                                    comparison: SnapshotComparison?,
                                                    previousDate: Date?, error: String?) {
        let fm = FileManager.default
        let previous = latestPair()
        let comparison = previous.map { compare(current: report, previous: $0.latest) }

        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let stamp = stampFormatter.string(from: report.generatedAt)
            let suffix = UUID().uuidString.prefix(6)
            let base = "DictationScan-\(stamp)-\(suffix)"
            let jsonURL = directory.appendingPathComponent(base + ".json")
            let textURL = directory.appendingPathComponent(base + ".txt")
            try encoder.encode(report).write(to: jsonURL, options: .atomic)
            try textReport(report).write(to: textURL, atomically: true, encoding: .utf8)
            return (jsonURL, textURL, comparison, previous?.latest.generatedAt, nil)
        } catch {
            return (nil, nil, comparison, previous?.latest.generatedAt,
                    error.localizedDescription)
        }
    }

    static func compare(current: DictationReport,
                        previous: DictationReport) -> SnapshotComparison {
        let currentVersions = Set(current.versionFindings.map(\.match))
        let previousVersions = Set(previous.versionFindings.map(\.match))
        let currentBundles = Set(current.bundles.map(\.name))
        let previousBundles = Set(previous.bundles.map(\.name))

        var identityChanges: [String] = []
        let previousFields = Dictionary(previous.identity.map { ($0.name, $0.value) },
                                        uniquingKeysWith: { _, later in later })
        for field in current.identity {
            let old = previousFields[field.name] ?? nil
            if old != field.value {
                identityChanges.append("\(field.name): \(old ?? "unavailable") → \(field.value ?? "unavailable")")
            }
        }

        return SnapshotComparison(
            previousDate: previous.generatedAt,
            addedVersionStrings: currentVersions.subtracting(previousVersions).sorted(),
            removedVersionStrings: previousVersions.subtracting(currentVersions).sorted(),
            addedBundleNames: currentBundles.subtracting(previousBundles).sorted(),
            removedBundleNames: previousBundles.subtracting(currentBundles).sorted(),
            identityChanges: identityChanges,
            pathMatchDelta: current.pathMatches.count - previous.pathMatches.count,
            bundleDelta: current.bundles.count - previous.bundles.count,
            versionFindingDelta: current.versionFindings.count - previous.versionFindings.count)
    }

    static func textReport(_ report: DictationReport) -> String {
        var lines: [String] = []
        lines.append("YumEdit PoC — read-only dictation scan")
        lines.append("Generated: \(report.generatedAt.formatted(.iso8601))")
        lines.append("App: \(report.appVersion) (\(report.appBuild)) · route \(report.route)")
        lines.append("iOS \(report.osVersion) (\(report.osBuild)) · hw.machine=\(report.hwMachine)")
        lines.append("")
        lines.append("READ-ONLY: no system file or preference was written. A successful read does not prove what caused a dictation failure.")
        lines.append("")

        lines.append("Identity")
        for field in report.identity {
            lines.append("  \(field.name): \(field.value ?? "unavailable")")
            lines.append("    source: \(field.source)")
            if let detail = field.detail { lines.append("    note: \(detail)") }
        }
        if !report.identityNotes.isEmpty {
            lines.append("  notes:")
            for note in report.identityNotes { lines.append("    - \(note)") }
        }
        lines.append("")

        lines.append("Grants (\(report.grants.filter(\.ok).count)/\(report.grants.count) ok)")
        for grant in report.grants {
            lines.append("  [\(grant.ok ? "ok" : "FAILED")] \(grant.target)")
            lines.append("    \(grant.detail)")
        }
        lines.append("")

        lines.append("Counts")
        lines.append("  matched paths: \(report.stats.pathMatchCount)")
        lines.append("  asset bundles: \(report.stats.bundleCount)")
        lines.append("  version findings: \(report.stats.versionFindingCount)")
        lines.append("  MobileAsset/UAF files: \(report.stats.mobileAssetFileCount)")
        lines.append("  log candidates: \(report.stats.logCandidateCount), previews: \(report.stats.logPreviewCount)")
        lines.append("  entries visited: \(report.stats.nodesVisited), directories: \(report.stats.directoriesRead)")
        lines.append("  unreadable dirs: \(report.stats.unreadableDirectories), depth skips: \(report.stats.depthSkips), node-limit skips: \(report.stats.nodeLimitSkips)")
        lines.append("  metadata files read: \(report.stats.metadataFilesScanned), size skips: \(report.stats.metadataFilesSkippedSize), limit skips: \(report.stats.metadataFilesSkippedLimit), unreadable: \(report.stats.metadataUnreadable)")
        lines.append("  truncated: paths=\(report.stats.pathMatchesTruncated), bundles=\(report.stats.bundlesTruncated), findings=\(report.stats.versionFindingsTruncated)")
        lines.append("  duration: \(String(format: "%.1f", report.stats.durationSeconds)) s, timed out: \(report.stats.timedOut)")
        lines.append("")

        lines.append("Bounds")
        for bound in report.bounds { lines.append("  - \(bound)") }
        if !report.notes.isEmpty {
            lines.append("")
            lines.append("Scan notes")
            for note in report.notes { lines.append("  - \(note)") }
        }

        lines.append("")
        lines.append("Asset bundles (\(report.bundles.count))")
        for bundle in report.bundles {
            let childBundles = bundle.childBundles.isEmpty ? "-" : bundle.childBundles.joined(separator: ", ")
            lines.append("  \(bundle.path)")
            lines.append("    children=\(bundle.directChildren) directSize=\(bundle.directSize) childBundles=[\(childBundles)]")
        }

        lines.append("")
        lines.append("Version findings (\(report.versionFindings.count))")
        for finding in report.versionFindings {
            lines.append("  [\(finding.kind)] \(finding.match)")
            lines.append("    \(finding.path)")
            lines.append("    \(finding.context)")
        }

        lines.append("")
        lines.append("MobileAsset/UAF files (\(report.mobileAssetFiles.count))")
        for file in report.mobileAssetFiles {
            lines.append("  [\(file.kind)] \(file.path) size=\(file.size)")
        }

        lines.append("")
        lines.append("Log previews (\(report.logPreviews.count) of \(report.stats.logCandidateCount) candidates)")
        for preview in report.logPreviews {
            lines.append("  \(preview.path) size=\(preview.size) truncated=\(preview.truncated)")
            lines.append(preview.preview)
            lines.append("  ---")
        }

        lines.append("")
        lines.append("Matched paths (\(report.pathMatches.count))")
        for match in report.pathMatches {
            lines.append("  [\(match.matchedTerms.joined(separator: ","))] \(match.path)")
        }

        return lines.joined(separator: "\n")
    }
}
