//
//  ContentView.swift
//  AppLanguagePoC
//

import SwiftUI

struct ContentView: View {
    @StateObject private var model = PoCController()
    @State private var showWriteConfirmation = false
    @State private var showRestoreConfirmation = false

    var body: some View {
        NavigationStack {
            Form {
                routeSection

                if model.isScanning {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("正在获取访问权限并扫描偏好文件…")
                        }
                    } footer: {
                        Text("Splork 的 inode 扫描可能需要约 10 秒。只读发现不会写入偏好文件；worse_query 获取访问时会临时替换 App Group 的 Library/Caches 符号链接。")
                    }
                }

                if let error = model.scanError {
                    Section("扫描失败") {
                        Text(error).foregroundStyle(.red)
                    }
                }

                if let scan = model.scanResult {
                    grantSection(scan)
                    globalSection(scan)
                    overrideSection(scan)
                    otherSection(scan)
                    scanStatsSection(scan)
                    writeSection(scan)
                }

                if let outcome = model.editOutcome {
                    outcomeSection(outcome)
                }

                if model.scanResult != nil {
                    backupsSection()
                }

                Section("先只读") {
                    Text("修改前先运行发现。默认模式只列出 plist 并显示 AppleLanguages，不写偏好文件；worse_query 获取访问时会临时替换 App Group 的 Library/Caches 符号链接。写入测试默认关闭，需先打开保护开关并确认弹窗。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("在设备结果出来前，本 PoC 不声称任何路线适用于当前系统。授权、读取、写入和读回结果分别报告。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("App 语言 PoC")
        }
        .alert("写入真实偏好数据？", isPresented: $showWriteConfirmation) {
            Button("取消", role: .cancel) {}
            Button("写入", role: .destructive) { model.runWriteTest() }
        } message: {
            Text("目标：\(model.selectedTarget?.path ?? "none")\nAppleLanguages 首选语言 → \(model.languageCode)\n\n写入前会将该文件逐字节备份到 Documents/AppLanguageBackups，写入后读回校验。系统应用更改需要重启设备；若是单 App 覆盖，需完全退出目标 App。")
        }
        .alert("恢复最近一次备份？", isPresented: $showRestoreConfirmation) {
            Button("取消", role: .cancel) {}
            Button("恢复", role: .destructive) { model.runRestore() }
        } message: {
            Text("目标：\(model.selectedTarget?.path ?? "none")\n\n会将该路径在 Documents/AppLanguageBackups 中最新的一份备份原位写回，并逐字节读回校验。")
        }
    }

    // MARK: - Route

    private var routeSection: some View {
        Section {
            Picker("漏洞实现方式", selection: $model.route) {
                ForEach(RouteChoice.allCases) { route in
                    Text(route.label).tag(route)
                }
            }
            .pickerStyle(.segmented)
            .disabled(model.isScanning || model.isEditing)

            Text(model.route.summary)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button {
                model.runReadOnlyScan()
            } label: {
                Label("运行只读发现", systemImage: "magnifyingglass")
            }
            .disabled(model.isScanning || model.isEditing)
        } header: {
            Text("1 · 访问")
        } footer: {
            Text("两条路线分别测试。请记录结果中显示的系统版本，不要假设是 27.3。worse_query 需要可用的 App Group；Splork 在 27.3+ 需要 VoiceShortcuts 的 mach-lookup 权限（参考 YumEdit build 28 说明）。")
        }
    }

    // MARK: - Results

    private func grantSection(_ scan: ScanResult) -> some View {
        Section {
            ForEach(scan.grants) { grant in
                VStack(alignment: .leading, spacing: 4) {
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
            Text("路线 \(scan.routeLabel) · iOS \(scan.osVersion) (\(scan.osBuild))")
        } footer: {
            Text("绿色图标表示调用返回并消费了沙盒扩展；文件是否真的可读以下方扫描结果为准。")
        }
    }

    private func globalSection(_ scan: ScanResult) -> some View {
        Section {
            LabeledContent("运行时首选语言") {
                Text(scan.runtimePreferredLanguages.joined(separator: ", "))
                    .font(.callout.monospaced())
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("运行时区域") {
                Text(scan.runtimeLocaleIdentifier)
                    .font(.callout.monospaced())
            }
            if scan.global.readable {
                LabeledContent("AppleLanguages") {
                    Text(scan.global.appleLanguages?.joined(separator: ", ") ?? "（缺失）")
                        .font(.callout.monospaced())
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("AppleLocale") {
                    Text(scan.global.appleLocale ?? "（缺失）")
                        .font(.callout.monospaced())
                }
            } else {
                Text("无法读取：\(scan.global.error ?? "unknown")")
                    .foregroundStyle(.red)
            }
            if !scan.global.languageValues.isEmpty {
                ForEach(scan.global.languageValues.keys.sorted(), id: \.self) { key in
                    LabeledContent(key) {
                        Text(scan.global.languageValues[key] ?? "")
                            .font(.caption)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
        } header: {
            Text("2 · 全局语言")
        } footer: {
            Text(scan.global.path)
                .font(.caption2.monospaced())
        }
    }

    private func overrideSection(_ scan: ScanResult) -> some View {
        Section {
            if scan.overrides.isEmpty {
                Text("扫描到的偏好文件中没有单 App 的 AppleLanguages 覆盖。这不代表一定不存在：扫描只覆盖页脚所列路径下可读的 plist。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(scan.overrides) { file in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(file.bundleID ?? file.scope)
                            .font(.callout.weight(.semibold))
                        Text(file.appleLanguages?.joined(separator: ", ") ?? "-")
                            .font(.callout.monospaced())
                        if let locale = file.appleLocale {
                            Text("AppleLocale：\(locale)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(file.path)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        } header: {
            Text("3 · 单 App 覆盖 (\(scan.overrides.count))")
        }
    }

    private func otherSection(_ scan: ScanResult) -> some View {
        Section {
            if scan.otherLanguageFiles.isEmpty {
                Text("未找到其他语言相关键。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                DisclosureGroup("其他语言相关文件 (\(scan.otherLanguageFiles.count))") {
                    ForEach(scan.otherLanguageFiles.prefix(80)) { file in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.path)
                                .font(.caption2.monospaced())
                                .textSelection(.enabled)
                            ForEach(file.languageValues.keys.sorted(), id: \.self) { key in
                                Text("\(key) = \(file.languageValues[key] ?? "")")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if scan.otherLanguageFiles.count > 80 {
                        Text("仅显示前 80 项，共 \(scan.otherLanguageFiles.count) 项。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("4 · 其他语言相关偏好")
        }
    }

    private func scanStatsSection(_ scan: ScanResult) -> some View {
        Section("扫描统计") {
            LabeledContent("App 容器", value: "\(scan.containerCount)")
            LabeledContent("已解析 plist", value: "\(scan.scannedPlists)")
            LabeledContent("耗时", value: String(format: "%.1f s", scan.finishedAt.timeIntervalSince(scan.startedAt)))
            ForEach(scan.notes, id: \.self) { note in
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Write test

    private func writeSection(_ scan: ScanResult) -> some View {
        Section {
            if scan.route != model.route {
                Text("本次扫描后路线已改变。写入前请先用当前路线重新运行只读发现。")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            Toggle(isOn: $model.guardEnabled) {
                Text("启用写入测试")
            }
            .disabled(scan.route != model.route)

            if model.guardEnabled {
                TextField("首选语言（例如 zh-Hans）", text: $model.languageCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.callout.monospaced())

                if model.writeTargets.isEmpty {
                    Text("没有可写目标：全局 plist 不可读，且未找到单 App 覆盖。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("目标", selection: $model.writeTargetPath) {
                        ForEach(model.writeTargets) { target in
                            Text(target.label).tag(target.path)
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(model.isEditing)
                }

                Text("只修改 AppleLanguages 数组。写入前会先写备份并校验；写入后读回完整字典和新值。不匹配则恢复原字节并校验。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Button {
                showWriteConfirmation = true
            } label: {
                Label("备份并写入测试…", systemImage: "exclamationmark.triangle")
            }
            .disabled(!model.canWrite)

            Button {
                showRestoreConfirmation = true
            } label: {
                Label("恢复该目标的最近备份…", systemImage: "arrow.uturn.backward")
            }
            .disabled(!model.canRestore)

            if let target = model.selectedTarget {
                Text("目标路径：\(target.path)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } header: {
            Text("5 · 受保护写入测试（需手动开启）")
        } footer: {
            Text("写入测试默认关闭。直接写文件可能被 cfprefsd 覆盖或在受保护文件上失败；读回成功只证明磁盘字节已变。恢复依赖下方备份。")
        }
    }

    private func outcomeSection(_ outcome: EditOutcome) -> some View {
        Section("最近一次操作") {
            Label(outcome.success ? "成功" : "失败",
                  systemImage: outcome.success ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(outcome.success ? .green : .red)
            Text(outcome.message)
                .font(.callout)
            if let backup = outcome.backupPath {
                Text(backup)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private func backupsSection() -> some View {
        Section("备份") {
            if model.backups.isEmpty {
                Text("暂无备份。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.backups) { backup in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(backup.originalPath)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                        Text("\(backup.createdAt.formatted()) · \(backup.byteCount) B · 路线 \(backup.route) · \(backup.requestedLanguage)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(backup.sha256)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
