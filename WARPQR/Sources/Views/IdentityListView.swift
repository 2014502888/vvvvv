import SwiftUI

struct IdentityListView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.presentationMode) private var presentationMode
    var showsDoneButton: Bool = false
    @State private var showBatch = false

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    var body: some View {
        List {
            Section {
                if app.identities.isEmpty {
                    Text("还没有身份，点下方「批量注册身份」注册。")
                        .font(.footnote).foregroundColor(.secondary)
                } else {
                    ForEach(Array(app.identities.enumerated()), id: \.element.id) { index, identity in
                        Button { app.selectIdentity(index) } label: {
                            row(index: index, identity: identity)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in app.deleteIdentity(at: offsets) }
                }
            }

            Section {
                Button { showBatch = true } label: {
                    Label("批量注册身份", systemImage: "plus.circle.fill")
                }
                Text("点击行可切换当前身份，左滑可删除。身份只是 Cloudflare 的免费注册凭证，删除后已经扫进小火箭的节点仍可继续使用。")
                    .font(.footnote).foregroundColor(.secondary)
            }
        }
        .navigationTitle("身份管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .sheet(isPresented: $showBatch) {
            BatchRegisterView().environmentObject(app)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if showsDoneButton {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("完成") { presentationMode.wrappedValue.dismiss() }
            }
        }
    }

    private func row(index: Int, identity: WARPIdentity) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("身份 #\(index + 1)").font(.headline).foregroundColor(.primary)
                Text("IPv4 \(identity.ipv4) · Reserved \(identity.reservedText)")
                    .font(.caption).foregroundColor(.secondary)
                Text("注册于 \(Self.formatter.string(from: identity.createdAt))")
                    .font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            if index == app.currentIndex {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.accentColor)
                    .font(.title3)
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }
}