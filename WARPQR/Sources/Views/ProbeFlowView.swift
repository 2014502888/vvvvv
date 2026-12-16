import SwiftUI

struct ProbeFlowView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()

            if app.isProbing {
                ProbeView()
            } else if !app.results.isEmpty {
                ResultsView()
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text("已取消测速").font(.headline)
                    Button("关闭") { app.showProbeFlow = false }
                        .buttonStyle(.borderedProminent)
                }
            }

            if let toast = app.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.78))
                        .cornerRadius(20)
                        .padding(.bottom, 44)
                }
                .transition(.opacity)
            }
        }
        .interactiveDismissDisabled(app.isProbing)
    }
}