import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.presentationMode) private var presentationMode
    @AppStorage("nodeCount") private var nodeCount: Int = 8
    @AppStorage("probeTimeout") private var probeTimeout: Double = 2.5
    @AppStorage("concurrency") private var concurrency: Int = 24
    @AppStorage("deepProbe") private var deepProbe: Bool = false
    @State private var showBatch = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("测速设置")) {
                    Stepper(value: $nodeCount, in: 1...20) {
                        HStack {
                            Text("节点数量")
                            Spacer()
                            Text("\(nodeCount) 个").foregroundColor(.secondary)
                        }
                    }
                    Stepper(value: $probeTimeout, in: 0.5...5.0, step: 0.5) {
                        HStack {
                            Text("握手超时")
                            Spacer()
                            Text(String(format: "%.1f 秒", probeTimeout)).foregroundColor(.secondary)
                        }
                    }
                    Stepper(value: $concurrency, in: 4...64, step: 4) {
                        HStack {
                            Text("并发探测数")
                            Spacer()
                            Text("\(concurrency)").foregroundColor(.secondary)
                        }
                    }
                    Toggle("深度测速模式", isOn: $deepProbe)
                    Text(deepProbe
                         ? "已开启：候选入口从约 55 个扩大到约 235 个（每网段多抽 IP、覆盖更多端口，自动提高并发），耗时约 20~40 秒，更容易找到延迟更低的入口。"
                         : "已关闭（标准测速）：约 55 个候选入口，耗时约 10 秒。开启后候选扩大到约 235 个，更容易找到延迟更低的入口。")
                        .font(.footnote).foregroundColor(.secondary)
                }

                Section(header: Text("身份管理"), footer: Text("每个身份是一台独立的 WARP 虚拟设备，可以分别给不同设备使用，互不挤下线。")) {
                    NavigationLink(destination: IdentityListView()) {
                        HStack {
                            Text("身份列表")
                            Spacer()
                            Text("\(app.identities.count) 个").foregroundColor(.secondary)
                        }
                    }
                    Button { showBatch = true } label: {
                        Label("批量注册身份", systemImage: "plus.circle")
                    }
                }

                Section(header: Text("关于")) {
                    Text("本 App 不是 VPN 客户端。它只负责向 Cloudflare WARP 免费注册身份、用真实 WireGuard 握手检测最快入口，并把可用节点生成小火箭（Shadowrocket）可扫的二维码。")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("完成") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .sheet(isPresented: $showBatch) {
                BatchRegisterView().environmentObject(app)
            }
        }
        .navigationViewStyle(.stack)
    }
}