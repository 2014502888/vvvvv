import SwiftUI
import UIKit

struct ResultsView: View {
    @EnvironmentObject var app: AppState
    @State private var page: Int = 0

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                VStack(spacing: 0) {
                    TabView(selection: $page) {
                        ForEach(Array(app.results.enumerated()), id: \.element.id) { index, node in
                            ResultPage(node: node).tag(index)
                        }
                    }
                    .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                    pageBar
                }
            }
            .navigationTitle(app.resultsTitle.isEmpty ? "节点二维码" : app.resultsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { app.showProbeFlow = false }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { app.startProbe() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .onChange(of: app.results) { _ in page = 0 }
        }
        .navigationViewStyle(.stack)
    }

    private var pageBar: some View {
        HStack {
            Button {
                if page > 0 { page -= 1 }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .disabled(page <= 0)

            Spacer()

            Text("\(app.results.isEmpty ? 0 : page + 1) / \(app.results.count)")
                .font(.subheadline.monospacedDigit())
                .foregroundColor(.secondary)

            Spacer()

            Button {
                if page < app.results.count - 1 { page += 1 }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .disabled(page >= app.results.count - 1)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 4)
    }
}

struct ResultPage: View {
    @EnvironmentObject var app: AppState
    let node: NodeResult
    @State private var qrImage: UIImage?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color.white)
                        .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 4)
                    if let image = qrImage {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .padding(12)
                    } else {
                        ProgressView()
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 320)
                .padding(.top, 8)

                VStack(spacing: 4) {
                    Text(node.name).font(.headline)
                    Text("\(node.address) · \(node.rttText)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    if let id = app.currentIdentity {
                        Text("身份 #\(app.currentIndex + 1) · IPv4 \(id.ipv4) · Reserved \(id.reservedText)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Text(node.uri)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(.horizontal, 16)

                HStack(spacing: 12) {
                    Button { save() } label: {
                        Label("保存到相册", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button { copyURI() } label: {
                        Label("复制链接", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 20)

                Text("打开小火箭 → 扫一扫 → 扫码导入")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .padding(.bottom, 10)
            }
            .padding(.horizontal, 16)
        }
        .onAppear {
            if qrImage == nil {
                qrImage = QRCodeRenderer.makeImage(from: node.uri)
            }
        }
    }

    private func save() {
        guard let image = qrImage else { return }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        app.showToast("二维码已保存到相册")
    }

    private func copyURI() {
        UIPasteboard.general.string = node.uri
        app.showToast("链接已复制")
    }
}