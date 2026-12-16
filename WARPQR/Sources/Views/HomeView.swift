import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @State private var activeSheet: HomeSheet?
    @AppStorage("nodeCount") private var nodeCount: Int = 8
    @AppStorage("probeTimeout") private var probeTimeout: Double = 2.5
    @AppStorage("deepProbe") private var deepProbe: Bool = false

    private enum HomeSheet: String, Identifiable {
        case settings
        case identities
        var id: String { rawValue }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        identitySection
                        startSection
                        if !app.results.isEmpty { lastResultSection }
                        tipsSection
                    }
                    .padding(16)
                }
            }
            .navigationTitle("WARP 节点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { activeSheet = .settings }) {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .sheet(item: $activeSheet) { item in
                switch item {
                case .settings:
                    SettingsView().environmentObject(app)
                case .identities:
                    NavigationView {
                        IdentityListView(showsDoneButton: true).environmentObject(app)
                    }
                    .navigationViewStyle(.stack)
                }
            }
            .fullScreenCover(isPresented: $app.showProbeFlow) {
                ProbeFlowView().environmentObject(app)
            }
            .alert("提示", isPresented: Binding(
                get: { app.alertMessage != nil },
                set: { if !$0 { app.alertMessage = nil } }
            )) {
                Button("好", role: .cancel) { app.alertMessage = nil }
            } message: {
                Text(app.alertMessage ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 当前身份

    private var identitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("当前身份").font(.headline)
                Spacer()
                Button { activeSheet = .identities } label: {
                    Text("管理").font(.subheadline)
                }
            }

            if app.identities.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("还没有 WARP 身份").font(.subheadline).foregroundColor(.secondary)
                    Text("身份是 Cloudflare WARP 的免费注册凭证。点「管理」可以注册单个或多个身份。")
                        .font(.footnote).foregroundColor(.secondary)
                }
                Button { activeSheet = .identities } label: {
                    Label("去注册身份", systemImage: "person.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(app.identities.indices, id: \.self) { i in
                            Button { app.selectIdentity(i) } label: {
                                Text("身份 #\(i + 1)")
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(i == app.currentIndex ? Color.accentColor : Color(.tertiarySystemFill))
                                    .foregroundColor(i == app.currentIndex ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
                if let id = app.currentIdentity {
                    VStack(spacing: 6) {
                        infoRow("IPv4", id.ipv4)
                        infoRow("Reserved", id.reservedText)
                        infoRow("注册时间", Self.dateFormatter.string(from: id.createdAt))
                    }
                }
            }
        }
        .card()
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).font(.footnote).foregroundColor(.secondary)
            Spacer()
            Text(value).font(.footnote.monospacedDigit())
        }
    }

    // MARK: - 开始测速

    private var startSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { app.startProbe() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                    Text("开始测速并生成二维码").fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(app.identities.isEmpty)

            Text("节点数量 \(nodeCount) 个 · 单点超时 \(String(format: "%.1f", probeTimeout)) 秒 · \(deepProbe ? "深度测速（约 235 个入口）" : "标准测速（约 55 个入口）")")
                .font(.footnote).foregroundColor(.secondary)
        }
        .card()
    }

    private var lastResultSection: some View {
        Button { app.showProbeFlow = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "qrcode").font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("查看上次结果").fontWeight(.medium)
                    Text(app.resultsTitle).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundColor(.secondary)
            }
            .foregroundColor(.primary)
        }
        .card()
    }

    // MARK: - 使用说明

    private var tipsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("使用说明").font(.headline)
            tip("1", "第一步：在「管理」里注册 WARP 身份（免费，可批量注册多个）。")
            tip("2", "第二步：点「开始测速」，App 会向 WARP 入口发真实握手包，挑延迟最低的生成节点。")
            tip("3", "第三步：打开小火箭（Shadowrocket）→ 扫一扫 → 扫描二维码导入节点。")
            tip("4", "二维码里含身份私钥，请勿公开或分享给他人。")
        }
        .card()
    }

    private func tip(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundColor(.white)
                .frame(width: 18, height: 18)
                .background(Color.accentColor)
                .clipShape(Circle())
            Text(text).font(.footnote).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}