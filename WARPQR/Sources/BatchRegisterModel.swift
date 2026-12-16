import Foundation
import SwiftUI

/// 批量注册多个身份：逐个调用注册接口，间隔 1.5 秒；遇到 429 限频等待 8 秒重试（最多 3 次）。
@MainActor
final class BatchRegisterModel: ObservableObject {
    enum ItemState: Equatable {
        case waiting
        case running
        case success
        case failed(String)
    }

    struct Item: Identifiable {
        let id = UUID()
        var state: ItemState = .waiting
        var identityID: UUID?
    }

    @Published var items: [Item] = []
    @Published var isRunning = false
    @Published var statusText = ""

    private let service = WARPRegistrationService()
    private var job: Task<Void, Never>?

    func start(count: Int, into app: AppState) {
        guard !isRunning else { return }
        items = (0..<max(1, count)).map { _ in Item() }
        isRunning = true
        statusText = ""
        job = Task { [weak self] in
            guard let self else { return }
            for index in self.items.indices {
                if Task.isCancelled { break }
                await self.register(itemAt: index, into: app)
                if index < self.items.count - 1 {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                }
            }
            self.isRunning = false
            self.statusText = ""
        }
    }

    func retry(index: Int, into app: AppState) {
        guard !isRunning, items.indices.contains(index) else { return }
        isRunning = true
        statusText = ""
        job = Task { [weak self] in
            guard let self else { return }
            await self.register(itemAt: index, into: app)
            self.isRunning = false
            self.statusText = ""
        }
    }

    private func register(itemAt index: Int, into app: AppState) async {
        guard items.indices.contains(index) else { return }
        items[index].state = .running
        var retries = 0
        while true {
            if Task.isCancelled {
                items[index].state = .failed("已取消")
                return
            }
            do {
                let identity = try await service.registerIdentity()
                items[index].state = .success
                items[index].identityID = identity.id
                app.addIdentity(identity)
                return
            } catch is CancellationError {
                items[index].state = .failed("已取消")
                return
            } catch let error as WARPERegistrationError {
                if case .rateLimited = error, retries < 3 {
                    retries += 1
                    statusText = "触发限频，等待 8 秒后重试（第 \(retries) 次）…"
                    try? await Task.sleep(nanoseconds: 8_000_000_000)
                    continue
                }
                items[index].state = .failed(error.localizedDescription)
                return
            } catch {
                items[index].state = .failed(error.localizedDescription)
                return
            }
        }
    }

    func cancel() {
        job?.cancel()
    }
}