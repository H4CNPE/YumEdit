//
//  LanguageScanner.swift
//  AppLanguagePoC
//
//  Read-only discovery of preference files that may hold the system and
//  per-app preferred languages.
//

import Foundation

struct GrantReport: Identifiable {
    let id = UUID()
    let routeLabel: String
    let target: String
    let ok: Bool
    let detail: String
}

struct LanguageFile: Identifiable {
    let id = UUID()
    let path: String
    let scope: String
    let bundleID: String?
    let appleLanguages: [String]?
    let appleLocale: String?
    let languageValues: [String: String]
    let size: Int
    let modified: Date?
}

struct GlobalLanguageState {
    let path: String
    let readable: Bool
    let appleLanguages: [String]?
    let appleLocale: String?
    let languageValues: [String: String]
    let error: String?
}

struct ScanResult {
    let route: RouteChoice
    let routeLabel: String
    let osVersion: String
    let osBuild: String
    let startedAt: Date
    let finishedAt: Date
    let grants: [GrantReport]
    let global: GlobalLanguageState
    let languageFiles: [LanguageFile]
    let containerCount: Int
    let scannedPlists: Int
    let notes: [String]
    let runtimePreferredLanguages: [String]
    let runtimeLocaleIdentifier: String

    var overrides: [LanguageFile] {
        languageFiles.filter { $0.appleLanguages != nil }
    }

    var otherLanguageFiles: [LanguageFile] {
        languageFiles.filter { $0.appleLanguages == nil }
    }
}

enum RouteChoice: Int, CaseIterable, Identifiable {
    case worseQuery = 1
    case splork = 2

    var id: Int { rawValue }
    var alRoute: ALRoute { ALRoute(rawValue: rawValue) ?? .worseQuery }

    var label: String {
        switch self {
        case .worseQuery: return "worse_query"
        case .splork: return "Splork(hotd0g)"
        }
    }

    var summary: String {
        switch self {
        case .worseQuery:
            return "App Group 的 Library/Caches 符号链接 + containermanagerd token（forcequitOS/worse_query）。"
        case .splork:
            return "VoiceShortcuts 书签解析 / hotd0g 路径遍历（huami1314/splork）。"
        }
    }
}

enum LanguageScanner {
    static let globalPreferencesPath = "/private/var/mobile/Library/Preferences/.GlobalPreferences.plist"
    static let globalPreferencesDirectory = "/private/var/mobile/Library/Preferences"
    static let managedPreferencesDirectory = "/private/var/mobile/Library/ManagedPreferences/mobile"
    static let libraryRoot = "/private/var/mobile/Library"
    static let appDataContainers = "/private/var/mobile/Containers/Data/Application"

    private static let maxPlistSize = 8 * 1024 * 1024
    private static let maxContainers = 400
    private static let maxGlobalFiles = 1200
    private static let maxFilesPerContainer = 200

    private static let plistKeys: [String] = [
        "AppleLanguages", "AppleLocale", "NSLanguages", "AppleLanguagesDidMigrate",
        "NSPreferredLanguages", "ApplePreferredLanguages"
    ]

    static func scan(route: RouteChoice) -> ScanResult {
        let started = Date()
        var grants: [GrantReport] = []
        var notes: [String] = []

        // Access to the whole user Library (Preferences + ManagedPreferences) and to
        // the app data containers. Both are existing directories.
        for target in [libraryRoot, appDataContainers] {
            let grant = ALAcquireAccess(route.alRoute, target)
            grants.append(GrantReport(
                routeLabel: route.label,
                target: target,
                ok: grant?.ok ?? false,
                detail: grant?.detail ?? "no result"))
        }

        let globalDirReadable = isListable(globalPreferencesDirectory)
        let containersReadable = isListable(appDataContainers)
        notes.append("Library listable=\(isListable(libraryRoot))  Preferences listable=\(globalDirReadable)  Application listable=\(containersReadable)")

        let fm = FileManager.default
        var scannedPlists = 0

        // MARK: Global language state
        let global = readGlobalState()
        if !global.readable {
            notes.append("Could not read \(globalPreferencesPath): \(global.error ?? "unknown error")")
        }

        // MARK: Flat preference directories
        var files: [LanguageFile] = []
        if globalDirReadable {
            files.append(contentsOf: scanFlatDirectory(
                globalPreferencesDirectory,
                scope: "system prefs",
                excluding: globalPreferencesPath,
                fm: fm,
                scanned: &scannedPlists,
                limit: maxGlobalFiles))
        } else {
            notes.append("\(globalPreferencesDirectory) is not listable with this route.")
        }

        if isListable(managedPreferencesDirectory) {
            files.append(contentsOf: scanFlatDirectory(
                managedPreferencesDirectory,
                scope: "managed prefs",
                excluding: nil,
                fm: fm,
                scanned: &scannedPlists,
                limit: maxGlobalFiles))
        }

        // MARK: App data containers
        var containerCount = 0
        if containersReadable, let names = try? fm.contentsOfDirectory(atPath: appDataContainers) {
            let sorted = names.filter { isUUIDLike($0) }.sorted()
            containerCount = sorted.count
            if sorted.count > maxContainers {
                notes.append("Scanning first \(maxContainers) of \(sorted.count) app containers.")
            }
            for containerName in sorted.prefix(maxContainers) {
                let containerPath = appDataContainers + "/" + containerName
                let bundleID = readBundleIdentifier(containerPath: containerPath)

                // 1. The app's own domain: Library/Preferences/<bundle-id>.plist.
                if let bundleID {
                    let ownPath = containerPath + "/Library/Preferences/" + bundleID + ".plist"
                    if let file = scanPlist(
                        atPath: ownPath,
                        scope: "app \(bundleID)",
                        bundleID: bundleID,
                        fm: fm,
                        scanned: &scannedPlists,
                        alwaysInclude: false) {
                        files.append(file)
                    }
                }

                // 2. Any other preference in the container that carries a
                //    language-related key (covers apps that split preferences).
                let prefDir = containerPath + "/Library/Preferences"
                if isListable(prefDir), let prefNames = try? fm.contentsOfDirectory(atPath: prefDir) {
                    var perContainer = 0
                    for name in prefNames.sorted() where name.hasSuffix(".plist") {
                        if perContainer >= maxFilesPerContainer { break }
                        perContainer += 1
                        let path = prefDir + "/" + name
                        if bundleID != nil && path.hasSuffix("/" + bundleID! + ".plist") { continue }
                        if let file = scanPlist(
                            atPath: path,
                            scope: "app \(bundleID ?? containerName)",
                            bundleID: bundleID,
                            fm: fm,
                            scanned: &scannedPlists,
                            alwaysInclude: false) {
                            files.append(file)
                        }
                    }
                }
            }
        } else {
            notes.append("\(appDataContainers) is not listable with this route.")
        }

        notes.append("Containers seen=\(containerCount)  plist files parsed=\(scannedPlists)  language-bearing files=\(files.count)")

        let finished = Date()
        return ScanResult(
            route: route,
            routeLabel: route.label,
            osVersion: ALOperatingSystemVersionString(),
            osBuild: ALOperatingSystemBuildString(),
            startedAt: started,
            finishedAt: finished,
            grants: grants,
            global: global,
            languageFiles: files,
            containerCount: containerCount,
            scannedPlists: scannedPlists,
            notes: notes,
            runtimePreferredLanguages: Locale.preferredLanguages,
            runtimeLocaleIdentifier: Locale.current.identifier)
    }

    // MARK: - Global state

    private static func readGlobalState() -> GlobalLanguageState {
        guard let data = readData(globalPreferencesPath) else {
            return GlobalLanguageState(
                path: globalPreferencesPath, readable: false,
                appleLanguages: nil, appleLocale: nil, languageValues: [:],
                error: "file unreadable or missing")
        }
        guard let dict = parsePlist(data) else {
            return GlobalLanguageState(
                path: globalPreferencesPath, readable: false,
                appleLanguages: nil, appleLocale: nil, languageValues: [:],
                error: "plist could not be decoded")
        }
        let languages = stringArray(dict["AppleLanguages"])
        let locale = dict["AppleLocale"] as? String
        let values = languageValues(in: dict)
        return GlobalLanguageState(
            path: globalPreferencesPath, readable: true,
            appleLanguages: languages, appleLocale: locale,
            languageValues: values, error: nil)
    }

    // MARK: - Directory scanning

    private static func scanFlatDirectory(_ dir: String,
                                          scope: String,
                                          excluding: String?,
                                          fm: FileManager,
                                          scanned: inout Int,
                                          limit: Int) -> [LanguageFile] {
        guard isListable(dir), let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        var out: [LanguageFile] = []
        for name in names.sorted() where name.hasSuffix(".plist") {
            if out.count >= limit { break }
            let path = dir + "/" + name
            if let excluding, path == excluding { continue }
            if let file = scanPlist(atPath: path, scope: scope, bundleID: nil,
                                    fm: fm, scanned: &scanned, alwaysInclude: false) {
                out.append(file)
            }
        }
        return out
    }

    private static func scanPlist(atPath path: String,
                                  scope: String,
                                  bundleID: String?,
                                  fm: FileManager,
                                  scanned: inout Int,
                                  alwaysInclude: Bool) -> LanguageFile? {
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return nil
        }
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return nil }
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0, size <= maxPlistSize else { return nil }
        guard let data = readData(path) else { return nil }
        scanned += 1
        guard let dict = parsePlist(data) else { return nil }

        let languages = stringArray(dict["AppleLanguages"])
        let locale = dict["AppleLocale"] as? String
        let values = languageValues(in: dict)
        guard alwaysInclude || !values.isEmpty || languages != nil || locale != nil else {
            return nil
        }
        return LanguageFile(
            path: path,
            scope: scope,
            bundleID: bundleID,
            appleLanguages: languages,
            appleLocale: locale,
            languageValues: values,
            size: size,
            modified: attrs[.modificationDate] as? Date)
    }

    // MARK: - Helpers

    private static func readBundleIdentifier(containerPath: String) -> String? {
        let metadata = containerPath + "/.com.apple.mobile_container_manager.metadata.plist"
        guard let data = readData(metadata), let dict = parsePlist(data) else { return nil }
        return dict["MCMMetadataIdentifier"] as? String
    }

    private static func readData(_ path: String) -> Data? {
        guard let data = FileManager.default.contents(atPath: path), !data.isEmpty else { return nil }
        return data
    }

    private static func parsePlist(_ data: Data) -> [String: Any]? {
        guard let object = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil) else { return nil }
        return object as? [String: Any]
    }

    private static func isListable(_ path: String) -> Bool {
        FileManager.default.isReadableFile(atPath: path)
    }

    private static func isUUIDLike(_ name: String) -> Bool {
        name.count == 36 && UUID(uuidString: name) != nil
    }

    private static func stringArray(_ value: Any?) -> [String]? {
        if let array = value as? [String] { return array }
        if let array = value as? [Any] {
            let strings = array.compactMap { $0 as? String }
            return strings.isEmpty ? nil : strings
        }
        return nil
    }

    private static func languageValues(in dict: [String: Any]) -> [String: String] {
        var out: [String: String] = [:]
        collectLanguageValues(dict, prefix: "", depth: 0, budget: &out)
        return out
    }

    private static func collectLanguageValues(_ dict: [String: Any],
                                              prefix: String,
                                              depth: Int,
                                              budget: inout [String: String]) {
        guard depth <= 3, budget.count < 24 else { return }
        for (key, value) in dict {
            let lower = key.lowercased()
            let looksRelevant = plistKeys.contains(key)
                || lower.contains("language")
                || lower.contains("locale")
            let fullKey = prefix.isEmpty ? key : prefix + "." + key
            if looksRelevant {
                budget[fullKey] = describe(value)
                // A domain may map bundle IDs to language arrays under one key
                // (for example AppleLanguages = { "com.foo" = (zh-Hans); }).
                // Flatten that shape so the per-app values are visible.
                if let nested = value as? [String: Any] {
                    flattenNested(nested, prefix: fullKey, depth: depth + 1, budget: &budget)
                }
            }
            if let nested = value as? [String: Any] {
                collectLanguageValues(nested, prefix: fullKey, depth: depth + 1, budget: &budget)
            }
        }
    }

    private static func flattenNested(_ dict: [String: Any],
                                      prefix: String,
                                      depth: Int,
                                      budget: inout [String: String]) {
        guard depth <= 4, budget.count < 24 else { return }
        for (key, value) in dict {
            let fullKey = prefix + "." + key
            if let nested = value as? [String: Any] {
                flattenNested(nested, prefix: fullKey, depth: depth + 1, budget: &budget)
            } else {
                budget[fullKey] = describe(value)
            }
        }
    }

    private static func describe(_ value: Any) -> String {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        if let array = value as? [Any] {
            let items = array.prefix(12).map { describe($0) }
            return "[" + items.joined(separator: ", ") + "]"
        }
        if let dict = value as? [String: Any] {
            return "{\(dict.count) keys}"
        }
        if let data = value as? Data {
            return "<data \(data.count) bytes>"
        }
        return String(describing: value)
    }
}
