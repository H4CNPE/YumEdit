//
//  PoCController.swift
//  AppLanguagePoC
//

import Foundation
import SwiftUI

struct WriteTarget: Identifiable, Hashable {
    let path: String
    let label: String
    let isGlobal: Bool

    var id: String { path }
}

@MainActor
final class PoCController: ObservableObject {
    @Published var route: RouteChoice = .worseQuery
    @Published var isScanning = false
    @Published var scanResult: ScanResult?
    @Published var scanError: String?

    @Published var guardEnabled = false
    @Published var languageCode = "zh-Hans"
    @Published var writeTargetPath = ""
    @Published var isEditing = false
    @Published var editOutcome: EditOutcome?
    @Published var backups: [BackupManifest] = []

    var writeTargets: [WriteTarget] {
        guard let scan = scanResult else { return [] }
        var targets: [WriteTarget] = []
        if scan.global.readable {
            targets.append(WriteTarget(
                path: scan.global.path,
                label: "全局 — .GlobalPreferences.plist",
                isGlobal: true))
        }
        for file in scan.overrides {
            let owner = file.bundleID ?? file.scope
            let current = file.appleLanguages?.joined(separator: ", ") ?? "-"
            targets.append(WriteTarget(
                path: file.path,
                label: "\(owner) — AppleLanguages：\(current)",
                isGlobal: false))
        }
        return targets
    }

    var selectedTarget: WriteTarget? {
        writeTargets.first { $0.path == writeTargetPath }
    }

    var isLanguageCodeValid: Bool {
        let value = languageCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 35 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    var canWrite: Bool {
        guard guardEnabled, !isScanning, !isEditing, isLanguageCodeValid,
              let scan = scanResult, scan.route == route, selectedTarget != nil else { return false }
        return true
    }

    var canRestore: Bool {
        guard guardEnabled, !isScanning, !isEditing,
              let scan = scanResult, scan.route == route, let target = selectedTarget else { return false }
        return backups.contains { $0.originalPath == target.path }
    }

    func runReadOnlyScan() {
        guard !isScanning, !isEditing else { return }
        let selectedRoute = route
        isScanning = true
        scanError = nil
        scanResult = nil
        editOutcome = nil
        writeTargetPath = ""

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                LanguageScanner.scan(route: selectedRoute)
            }.value
            await MainActor.run {
                self.scanResult = result
                if let global = self.writeTargets.first(where: { $0.isGlobal }) {
                    self.writeTargetPath = global.path
                } else {
                    self.writeTargetPath = self.writeTargets.first?.path ?? ""
                }
                self.backups = PreferenceEditor.loadBackups()
                self.isScanning = false
            }
        }
    }

    func runWriteTest() {
        guard canWrite, let target = selectedTarget, let scan = scanResult else { return }
        let language = languageCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let routeLabel = scan.routeLabel
        isEditing = true
        editOutcome = nil

        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                PreferenceEditor.applyLanguage(
                    to: target.path, language: language, routeLabel: routeLabel)
            }.value
            await MainActor.run {
                self.editOutcome = outcome
                self.backups = PreferenceEditor.loadBackups()
                self.isEditing = false
            }
        }
    }

    func runRestore() {
        guard canRestore, let target = selectedTarget else { return }
        isEditing = true
        editOutcome = nil

        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                PreferenceEditor.restoreLatest(for: target.path)
            }.value
            await MainActor.run {
                self.editOutcome = outcome
                self.backups = PreferenceEditor.loadBackups()
                self.isEditing = false
            }
        }
    }

    func refreshBackups() {
        backups = PreferenceEditor.loadBackups()
    }
}
