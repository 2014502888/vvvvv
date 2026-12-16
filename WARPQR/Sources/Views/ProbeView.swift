import SwiftUI

struct ProbeView: View {
    @EnvironmentObject var app: AppState

    private var total: Int { max(app.probeTotal, 1) }
    private var fraction: Double { Double(min(app.probeDone, total)) / Double(total) }

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 12)

            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 40, weight: .semibold))
                .foregroundColor(.accentColor)

            Text("正在测速").font(.title2).fontWeight(.bold)
            if app.probeIsDeep {
                Text("深度测速模式").font(.footnote).foregroundColor(.secondary)
            }

            Text("\(app.probeDone) / \(total)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()

            ProgressView(value: fraction)
                .padding(.horizontal, 36)

            Text("已找到 \(app.probeSuccessCount) 个可用节点")
                .font(.subheadline)
                .foregroundColor(.secondary)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(app.probeLogs.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.secondary)
                                .id(index)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(14)
                .padding(.horizontal, 20)
                .onChange(of: app.probeLogs.count) { _ in
                    if let last = app.probeLogs.indices.last {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }

            Button(action: { app.cancelProbe() }) {
                Text("取消")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }
}