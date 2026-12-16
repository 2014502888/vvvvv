import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var identities: [WARPIdentity] = []
    @Published var currentIndex: Int = 0
    @Published var showProbeFlow = false
    @Published var isProbing = false
    @Published var probeTotal = 0
    @Published var probeDone = 0
    @Published var probeSuccessCount = 0
    @Published var probeLogs: [String] = []
    /// 本次测速是否为深度模式（仅用于界面提示）
    @Published var probeIsDeep = false
    /// 每个身份各自保存自己的测速结果，互不串用
    @Published private var resultsByID: [UUID: [NodeResult]] = [:]
    @Published var alertMessage: String?
    @Published var toastMessage: String?

    private var cancelFlag: CancelFlag?

    init() {
        identities = IdentityStore.shared.load()
    }

    var currentIdentity: WARPIdentity? {
        guard identities.indices.contains(currentIndex) else { return nil }
        return identities[currentIndex]
    }

    /// 当前身份自己的测速结果（没测过就是空，不会显示别的身份的结果）
    var results: [NodeResult] {
        guard let id = currentIdentity?.id else { return [] }
        return resultsByID[id] ?? []
    }

    var resultsTitle: String {
        results.isEmpty ? "" : "身份 #\(currentIndex + 1) · \(results.count) 个节点"
    }

    func addIdentity(_ identity: WARPIdentity) {
        identities.append(identity)
        IdentityStore.shared.save(identities)
    }

    func selectIdentity(_ index: Int) {
        guard identities.indices.contains(index) else { return }
        currentIndex = index
    }

    func deleteIdentity(at offsets: IndexSet) {
        var remaining = identities
        remaining.remove(atOffsets: offsets)
        identities = remaining
        if identities.isEmpty {
            currentIndex = 0
        } else if currentIndex >= identities.count {
            currentIndex = identities.count - 1
        }
        pruneResults()
        IdentityStore.shared.save(identities)
    }

    private func pruneResults() {
        let alive = Set(identities.map { $0.id })
        resultsByID = resultsByID.filter { alive.contains($0.key) }
    }

    func showToast(_ text: String) {
        toastMessage = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if self?.toastMessage == text { self?.toastMessage = nil }
        }
    }

    /// 用当前身份向候选入口池发真实 WireGuard 握手包测速，结果按 RTT 排序后取前 N 个。
    func startProbe() {
        guard !isProbing else { return }
        guard let identity = currentIdentity else {
            alertMessage = "还没有 WARP 身份，请先在「身份管理」里注册。"
            return
        }
        let defaults = UserDefaults.standard
        let nodeCount = max(1, min(20, defaults.object(forKey: "nodeCount") as? Int ?? 8))
        let timeout = max(0.5, min(5.0, defaults.object(forKey: "probeTimeout") as? Double ?? 2.5))
        let concurrencyRaw = defaults.object(forKey: "concurrency") as? Int ?? 24
        let concurrency = max(4, min(64, concurrencyRaw))
        let deep = defaults.bool(forKey: "deepProbe")
        // 深度模式候选多，自动把并发抬到至少 48，避免耗时过长
        let effectiveConcurrency = deep ? max(concurrency, 48) : concurrency
        let identityNumber = currentIndex + 1
        let snapshot = identity
        let identityID = snapshot.id

        resultsByID[identityID] = nil
        probeLogs = []
        probeTotal = 0
        probeDone = 0
        probeSuccessCount = 0
        probeIsDeep = deep
        isProbing = true
        showProbeFlow = true
        let flag = CancelFlag()
        cancelFlag = flag

        Task.detached(priority: .userInitiated) { [weak self] in
            let candidates = EndpointCatalog.candidates(deep: deep)
            await MainActor.run { self?.probeTotal = candidates.count }

            let found = ProbeEngine.run(
                candidates: candidates,
                identity: snapshot,
                timeout: timeout,
                concurrency: effectiveConcurrency,
                cancel: flag
            ) { done, item in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.probeDone = done
                    if let item = item {
                        self.probeSuccessCount += 1
                        let line = "✔ " + item.endpoint.address + "  " + String(format: "%.0f", item.rttMs) + " ms"
                        self.probeLogs.append(line)
                        if self.probeLogs.count > 80 {
                            self.probeLogs.removeFirst(self.probeLogs.count - 80)
                        }
                    }
                }
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isProbing = false
                self.probeIsDeep = false
                self.cancelFlag = nil
                if flag.isCancelled {
                    self.showProbeFlow = false
                    return
                }
                if found.isEmpty {
                    self.showProbeFlow = false
                    self.alertMessage = "没有检测到可用节点。请确认网络可用后再试一次。"
                    return
                }
                let nodes = NodeBuilder.makeNodes(identity: snapshot, identityNumber: identityNumber, probeResults: found, count: nodeCount)
                self.resultsByID[identityID] = nodes
            }
        }
    }

    func cancelProbe() {
        cancelFlag?.cancel()
    }
}