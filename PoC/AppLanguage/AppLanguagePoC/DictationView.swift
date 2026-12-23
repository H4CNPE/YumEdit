//
//  DictationView.swift
//  AppLanguagePoC
//
//  Second tab: read-only dictation diagnostic. It never writes to system
//  files or preferences; reports are saved only inside this app's Documents.
//

import SwiftUI

struct DictationScanOutcome {
    let report: DictationReport
    let jsonURL: URL?
    let textURL: URL?
    let comparison: SnapshotComparison?
    let previousDate: Date?
    let saveError: String?
}

@MainActor
final class DictationController: ObservableObject {
    @Published var isScanning = false
    @Published var status = ""
    @Published var report: DictationReport?
    @Published var jsonURL: URL?
    @Published var textURL: URL?
    @Published var error: String?
    @Published var comparison: SnapshotComparison?
    @Published var previousDate: Date?
    @Published var savedAt: Date?
    @Published var route: RouteChoice = .splork

    init() {
        loadLatest()
    }

    func loadLatest() {
        guard let latest = DictationStore.loadLatest() else { return }
        report = latest.report
        jsonURL = latest.jsonURL
        textURL = latest.textURL
        comparison = latest.comparison
        previousDate = latest.previousDate
        savedAt = latest.report.generatedAt
    }

    func runScan() {
        guard !isScanning else { return }
        isScanning = true
        error = nil
        status = "开始只读扫描…"

        let selectedRoute = route
        let progress: @Sendable (String) -> Void = { [weak self] message in
            Task { @MainActor in
                self?.status = message
            }
        }

        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> DictationScanOutcome in
                let report = DictationScanner.scan(route: selectedRoute, progress: progress)
                let saved = DictationStore.save(report)
                return DictationScanOutcome(
                    report: report,
                    jsonURL: saved.jsonURL,
                    textURL: saved.textURL,
                    comparison: saved.comparison,
                    previousDate: saved.previousDate,
                    saveError: saved.error)
            }.value

            report = outcome.report
            jsonURL = outcome.jsonURL
            textURL = outcome.textURL
            comparison = outcome.comparison
            previousDate = outcome.previousDate
            savedAt = outcome.report.generatedAt
            if let saveError = outcome.saveError {
                error = "扫描完成，但报告保存失败：\(saveError)"
                status = "扫描完成，报告未保存。"
            } else {
                status = "扫描完成。"
            }
            isScanning = false
        }
    }
}

struct DictationView: View {
    @StateObject private var model = DictationController()

    var body: some View {
        NavigationStack {
            Form {
                scanSection

                if let error = model.error {
                    Section("扫描") {
                        Text(error).foregroundStyle(.red)
                    }
                }

                if let report = model.report {
                    identitySection(report)
                    grantsSection(report)
                    summarySection(report)
                    bundlesSection(report)
                    versionSection(report)
                    mobileAssetSection(report)
                    logsSection(report)
                    boundsSection(report)
                    reportSection(report)

                    if let comparison = model.comparison {
                        comparisonSection(comparison)
                    }
                }
            }
            .navigationTitle("听写")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if let url = model.jsonURL {
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Run

    private var scanSection: some View {
        Section {
            Picker("漏洞实现方式", selection: $model.route) {
                ForEach(RouteChoice.allCases) { route in
                    Text(route.label).tag(route)
                }
            }
            .pickerStyle(.segmented)
            .disabled(model.isScanning)

            Text(model.route.summary)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button {
                model.runScan()
            } label: {
                Label("运行只读听写扫描", systemImage: "waveform")
            }
            .disabled(model.isScanning)

            if model.isScanning {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(model.status.isEmpty ? "扫描中…" : model.status)
                        .font(.footnote)
                }
            } else if !model.status.isEmpty {
                Text(model.status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let savedAt = model.savedAt, !model.isScanning {
                Text("上次报告：\(savedAt.formatted())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("只读诊断")
        } footer: {
            Text("可选择 worse_query 或 Splork(hotd0g)。本页不会写入、删除、重命名或更改任何系统文件或偏好的权限；报告和快照只写入本 App 的 Documents。读取成功不能证明听写故障的原因。")
        }
    }

    // MARK: - Identity

    private func identitySection(_ report: DictationReport) -> some View {
        Section {
            LabeledContent("iOS", value: "\(report.osVersion) (\(report.osBuild))")
            LabeledContent("hw.machine", value: report.hwMachine)
            ForEach(report.identity) { field in
                VStack(alignment: .leading, spacing: 2) {
                    LabeledContent(field.name) {
                        Text(field.value ?? "不可用")
                            .font(.callout.monospaced())
                            .foregroundStyle(field.value == nil ? .secondary : .primary)
                            .multilineTextAlignment(.trailing)
                    }
                    Text(field.source)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let detail = field.detail {
                        Text(detail)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
        } header: {
            Text("身份信息")
        } footer: {
            Text(report.identityNotes.joined(separator: "\n"))
                .font(.caption2)
        }
    }

    // MARK: - Grants

    private func grantsSection(_ report: DictationReport) -> some View {
        Section {
            ForEach(report.grants) { grant in
                VStack(alignment: .leading, spacing: 2) {
                    Label {
                        Text(grant.target)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    } icon: {
                        Image(systemName: grant.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(grant.ok ? .green : .red)
                    }
                    Text(grant.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        } header: {
            Text("Splork 授权结果")
        } footer: {
            Text("绿色图标表示调用返回并消费了沙盒扩展，或路径可读；根目录是否真的可列出以下方计数为准。")
        }
    }

    // MARK: - Summary

    private func summarySection(_ report: DictationReport) -> some View {
        let stats = report.stats
        let skips = [
            stats.depthSkips > 0 ? "深度跳过 \(stats.depthSkips)" : nil,
            stats.nodeLimitSkips > 0 ? "节点上限跳过 \(stats.nodeLimitSkips)" : nil,
            stats.unreadableDirectories > 0 ? "不可读目录 \(stats.unreadableDirectories)" : nil,
            stats.metadataFilesSkippedSize > 0 ? "元数据大小跳过 \(stats.metadataFilesSkippedSize)" : nil,
            stats.metadataFilesSkippedLimit > 0 ? "元数据数量跳过 \(stats.metadataFilesSkippedLimit)" : nil,
            stats.versionFindingsTruncated > 0 ? "字符串结果截断 \(stats.versionFindingsTruncated)" : nil,
            stats.pathMatchesTruncated > 0 ? "路径截断 \(stats.pathMatchesTruncated)" : nil,
            stats.bundlesTruncated > 0 ? "bundle 截断 \(stats.bundlesTruncated)" : nil,
        ].compactMap { $0 }

        return Section {
            LabeledContent("匹配路径", value: "\(stats.pathMatchCount)")
            LabeledContent("资源 bundle", value: "\(stats.bundleCount)")
            LabeledContent("版本字符串", value: "\(stats.versionFindingCount)")
            LabeledContent("MobileAsset/UAF 文件", value: "\(stats.mobileAssetFileCount)")
            LabeledContent("日志候选", value: "\(stats.logCandidateCount)")
            LabeledContent("访问条目", value: "\(stats.nodesVisited)")
            LabeledContent("读取目录", value: "\(stats.directoriesRead)")
            LabeledContent("读取元数据文件", value: "\(stats.metadataFilesScanned)")
            LabeledContent("耗时", value: String(format: "%.1f s", stats.durationSeconds))
            if stats.timedOut {
                Text("已达到时间上限，结果不完整。")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if !skips.isEmpty {
                Text(skips.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("计数")
        }
    }

    // MARK: - Bundles

    private func bundlesSection(_ report: DictationReport) -> some View {
        Section {
            if report.bundles.isEmpty {
                Text("在扫描根目录和深度限制内未找到 .bundle 目录。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                DisclosureGroup("资源 bundle（\(report.bundles.count)）") {
                    ForEach(report.bundles.prefix(80)) { bundle in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bundle.name)
                                .font(.callout.weight(.semibold))
                            Text(bundle.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Text("子项 \(bundle.directChildren) · 直接大小 \(bundle.directSize) B")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if !bundle.childBundles.isEmpty {
                                Text("子 bundle：\(bundle.childBundles.joined(separator: ", "))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if report.bundles.count > 80 {
                        Text("仅显示前 80 项，共 \(report.bundles.count) 项；完整内容在保存的报告里。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("语音/助手资源 bundle")
        }
    }

    // MARK: - Versions

    private func versionSection(_ report: DictationReport) -> some View {
        Section {
            if report.versionFindings.isEmpty {
                Text("在已扫描的元数据中未找到类似 3100.50009.81816.13.303353,0 的版本字符串，也未找到字面量 81816。结果受报告中的深度、大小和文件数量限制。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                DisclosureGroup("疑似版本字符串（\(report.versionFindings.count)）") {
                    ForEach(report.versionFindings.prefix(60)) { finding in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(finding.kind): \(finding.match)")
                                .font(.caption.monospaced())
                            Text(finding.context)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Text(finding.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    if report.versionFindings.count > 60 {
                        Text("仅显示前 60 项，共 \(report.versionFindings.count) 项；完整内容在保存的报告里。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("版本字符串")
        }
    }

    // MARK: - MobileAsset

    private func mobileAssetSection(_ report: DictationReport) -> some View {
        Section {
            if report.mobileAssetFiles.isEmpty {
                Text("在扫描根目录内未找到 MobileAsset/UAF 元数据或数据库文件。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                DisclosureGroup("MobileAsset/UAF 文件（\(report.mobileAssetFiles.count)）") {
                    ForEach(report.mobileAssetFiles.prefix(60)) { file in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.path)
                                .font(.caption2.monospaced())
                                .textSelection(.enabled)
                            Text("\(file.kind) · \(file.size) B")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if report.mobileAssetFiles.count > 60 {
                        Text("仅显示前 60 项，共 \(report.mobileAssetFiles.count) 项；完整内容在保存的报告里。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("MobileAsset / UAF")
        }
    }

    // MARK: - Logs

    private func logsSection(_ report: DictationReport) -> some View {
        Section {
            if report.logPreviews.isEmpty {
                Text("未找到可读的 speech/assistant/siri/voice/coreaudio 日志文件（候选 \(report.stats.logCandidateCount) 个）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(report.logPreviews) { log in
                    DisclosureGroup {
                        Text(log.preview)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(log.path)
                                .font(.caption2.monospaced())
                                .textSelection(.enabled)
                            Text(logDescription(log))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Text("显示最新 \(report.logPreviews.count) 个候选文件，共 \(report.stats.logCandidateCount) 个。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("最近日志预览")
        }
    }

    private func logDescription(_ log: DictationLogPreview) -> String {
        let modified = log.modified?.formatted() ?? "无修改时间"
        let truncated = log.truncated ? "是" : "否"
        return "\(log.size) B · \(modified) · 尾部截断：\(truncated)"
    }

    // MARK: - Bounds and notes

    private func boundsSection(_ report: DictationReport) -> some View {
        Section {
            DisclosureGroup("扫描限制与说明") {
                ForEach(report.bounds, id: \.self) { bound in
                    Text(bound)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                ForEach(report.notes, id: \.self) { note in
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        } header: {
            Text("限制")
        }
    }

    // MARK: - Report

    private func reportSection(_ report: DictationReport) -> some View {
        Section {
            if let json = model.jsonURL {
                Text(json.path)
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
                ShareLink(item: json) {
                    Label("分享 JSON 报告", systemImage: "square.and.arrow.up")
                }
            }
            if let text = model.textURL {
                ShareLink(item: text) {
                    Label("分享文本报告", systemImage: "doc.text")
                }
            }
            Text("保存在 Documents/DictationScans。报告可能包含设备标识和日志片段；分享前请检查并清除敏感信息。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("报告")
        } footer: {
            Text("只会写入报告和快照文件，且只写入本 App 的 Documents。")
        }
    }

    // MARK: - Comparison

    private func comparisonSection(_ comparison: SnapshotComparison) -> some View {
        Section {
            LabeledContent("对比基准", value: comparison.previousDate.formatted())

            if comparison.identityChanges.isEmpty {
                LabeledContent("身份变化", value: "无")
            } else {
                ForEach(comparison.identityChanges, id: \.self) { change in
                    Text(change).font(.caption).foregroundStyle(.orange)
                }
            }

            if comparison.addedVersionStrings.isEmpty && comparison.removedVersionStrings.isEmpty {
                LabeledContent("版本字符串", value: "无变化")
            } else {
                if !comparison.addedVersionStrings.isEmpty {
                    Text("新增：\(comparison.addedVersionStrings.joined(separator: ", "))")
                        .font(.caption)
                }
                if !comparison.removedVersionStrings.isEmpty {
                    Text("移除：\(comparison.removedVersionStrings.joined(separator: ", "))")
                        .font(.caption)
                }
            }

            if comparison.addedBundleNames.isEmpty && comparison.removedBundleNames.isEmpty {
                LabeledContent("bundle 名称", value: "无变化")
            } else {
                if !comparison.addedBundleNames.isEmpty {
                    Text("新增 bundle：\(comparison.addedBundleNames.prefix(20).joined(separator: ", "))")
                        .font(.caption)
                }
                if !comparison.removedBundleNames.isEmpty {
                    Text("移除 bundle：\(comparison.removedBundleNames.prefix(20).joined(separator: ", "))")
                        .font(.caption)
                }
            }

            LabeledContent("匹配路径变化", value: "\(comparison.pathMatchDelta)")
            LabeledContent("bundle 变化", value: "\(comparison.bundleDelta)")
            LabeledContent("版本字符串变化", value: "\(comparison.versionFindingDelta)")
        } header: {
            Text("上一份快照")
        } footer: {
            Text("对比基准是本次运行前保存的报告。授权结果或系统状态不同都可能改变计数，不一定代表有实际变化。")
        }
    }
}

#Preview {
    DictationView()
}
