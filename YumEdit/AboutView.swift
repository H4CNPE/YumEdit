import SwiftUI

struct AboutView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    private let exploitContributors: [(name: String, handle: String, avatar: String, vulnerability: String)] = [
        ("Murkuwuwuwu", "Murkuwuwuwu", "Avatar-murkuwuwu", "worse_query"),
        ("forcequitOS", "forcequitOS", "Avatar-forcequitOS", "bad_query"),
        ("lostfnm", "lost_fnm", "Avatar-lostfnm", "hotd0g"),
        ("huami1314", "huami_1214", "Avatar-huami", "Splork(hotd0g)")
    ]
    private let contributors: [(name: String, handle: String, avatar: String)] = [
        ("HYumPiX", "HYumPiX", "Avatar-HYumPiX"),
        ("DawnToDusk_", "DawnToDusk_", "Avatar-DawnToDusk_")
    ]
    private let repositories: [(name: String, url: String)] = [
        ("H4CNPE / YumEdit", "https://github.com/H4CNPE/YumEdit"),
        ("forcequitOS / bad_query", "https://github.com/forcequitOS/bad_query"),
        ("forcequitOS / worse_query", "https://github.com/forcequitOS/worse_query"),
        ("lostfnm / hotd0g", "https://github.com/lostfnm/hotd0g"),
        ("huami1314 / splork", "https://github.com/huami1314/splork")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("漏洞贡献者").font(.title2.bold())
                    ForEach(exploitContributors, id: \.handle) { person in
                        contributorRow(name: person.name, handle: person.handle,
                                       avatar: person.avatar, vulnerability: person.vulnerability)
                    }
                    Text("贡献者").font(.headline).padding(.top, 4)
                    ForEach(contributors, id: \.handle) { person in
                        contributorRow(name: person.name, handle: person.handle,
                                       avatar: person.avatar, vulnerability: nil)
                    }
                    Text("GitHub 仓库").font(.headline).padding(.top, 4)
                    ForEach(repositories, id: \.url) { repository in
                        Button {
                            TapSound.play(.confirm)
                            if let url = URL(string: repository.url) { openURL(url) }
                        } label: {
                            Label(repository.name, systemImage: "chevron.left.forwardslash.chevron.right")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                    }
                    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "未知"
                    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "未知"
                    Text(YumLocalization.text("版本 \(version) · 构建 \(build)"))
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(20)
            }
            .navigationTitle("关于 YumEdit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { TapSound.play(); dismiss() }
            }}
        }
        .preferredColorScheme(.dark)
    }

    private func contributorRow(name: String, handle: String, avatar: String, vulnerability: String?) -> some View {
        Button {
            TapSound.play(.confirm)
            openURL(URL(string: "https://x.com/\(handle)")!)
        } label: {
            HStack(spacing: 12) {
                Image(avatar).resizable().scaledToFill()
                    .frame(width: 48, height: 48).clipShape(Circle())
                VStack(alignment: .leading) {
                    Text(name).font(.headline)
                    Text("@\(handle) · X").font(.caption).foregroundStyle(.secondary)
                    if let vulnerability {
                        Text(vulnerability).font(.caption2.weight(.semibold)).foregroundStyle(.cyan)
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
            }
            .padding(10).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}
