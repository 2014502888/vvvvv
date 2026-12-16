import SwiftUI

struct BatchRegisterView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.presentationMode) private var presentationMode
    @StateObject private var model = BatchRegisterModel()
    @State private var count = 1

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Stepper(value: $count, in: 1...10) {
                        HStack {
                            Text("注册数量")
                            Spacer()
                            Text("\(count) 个").foregroundColor(.secondary)
                        }
                    }
                    Text("Cloudflare 对注册接口有频率限制：每个身份之间间隔约 1.5 秒，遇到限频会自动等待后重试。")
                        .font(.caption).foregroundColor(.secondary)
                    Button(action: { model.start(count: count, into: app) }) {
                        Text(model.isRunning ? "注册中…" : (model.items.isEmpty ? "开始注册" : "重新开始"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isRunning)
                    if !model.statusText.isEmpty {
                        Text(model.statusText).font(.caption).foregroundColor(.orange)
                    }
                }
                .padding(16)

                List {
                    if model.items.isEmpty {
                        Text("选择数量后点「开始注册」。")
                            .font(.footnote).foregroundColor(.secondary)
                    } else {
                        ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 10) {
                                icon(for: item.state)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("身份 \(index + 1)").font(.subheadline)
                                    Text(text(for: item.state)).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                if case .failed = item.state {
                                    Button("重试") { model.retry(index: index, into: app) }
                                        .buttonStyle(.bordered)
                                        .disabled(model.isRunning)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle("批量注册身份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") {
                        model.cancel()
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .onDisappear { model.cancel() }
        }
        .navigationViewStyle(.stack)
    }

    @ViewBuilder
    private func icon(for state: BatchRegisterModel.ItemState) -> some View {
        switch state {
        case .waiting:
            Image(systemName: "clock").foregroundColor(.secondary)
        case .running:
            ProgressView()
        case .success:
            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundColor(.red)
        }
    }

    private func text(for state: BatchRegisterModel.ItemState) -> String {
        switch state {
        case .waiting:
            return "等待中"
        case .running:
            return "正在注册…"
        case .success:
            return "已成功添加到身份列表"
        case .failed(let message):
            return message
        }
    }
}