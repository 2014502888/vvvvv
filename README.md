# WARP节点（WARPQR）

一个独立的 iOS 小工具：把 Cloudflare WARP 的免费身份变成小火箭（Shadowrocket）能扫的 WireGuard 节点二维码。

- 不是 VPN 客户端，不跑隧道；只做三件事：**注册 WARP 身份 → 握手测速挑最快入口 → 生成二维码**。
- 纯 Swift / SwiftUI，最低 iOS 15.0，无任何第三方依赖（BLAKE2s 自己实现，X25519 / ChaChaPoly 用系统 CryptoKit）。
- 扫码得到的节点格式与 Windows 工具 `warp_qr.py` 完全一致（已在小火箭上验证可用）。

## 功能

| 页面 | 说明 |
|---|---|
| 首页 | 当前身份卡片（可切换 / 管理）、开始测速按钮、上次结果入口、使用说明 |
| 测速页 | 进度、已找到节点数、实时日志、可取消 |
| 结果页 | 大二维码（可左右翻页）、保存到相册、复制 `wireguard://` 链接、重新测速 |
| 设置 | 节点数量（1–20，默认 8）、握手超时（0.5–5 秒，默认 2.5）、并发数（默认 24）、深度测速模式（默认关） |
| 身份管理 | 身份列表（切换 / 左滑删除）、批量注册 1–10 个身份（逐个注册、限频自动等待重试、失败可单独重试） |

## 原理

1. **注册**：生成一对新的 X25519 密钥 → `POST https://api.cloudflareclient.com/v0a4005/reg` `{"key": 公钥}` → `PATCH /reg/{id}` `{"warp_enabled": true}`（带 `Authorization: Bearer token`）→ 从响应里拿 `ipv4`、`client_id`（base64 解码成 3 字节 `reserved`）、对端公钥。
   每注册一次就是 Cloudflare 里一台独立的虚拟设备，互不影响；多个身份可以给多台设备分别使用。
2. **测速**：从候选池里用该身份的真实私钥拼出 148 字节的 WireGuard 握手发起包（Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s，带 MAC1），通过 UDP 发出去；收到 `type=2` 响应就说明这个入口可用，记录 RTT。按 RTT 升序取前 N 个。
   - 标准测速：15 个 WARP 网段 × 10 个端口 + 25 个常用种子，每个网段随机 2 个 `IP:端口`，共约 55 个候选。
   - 深度测速（设置里开启）：每个网段随机 14 个不重复 IP、端口按端口表轮换（并自动把并发抬到至少 48），加上种子共约 235 个候选，耗时约 20~40 秒，更容易碰到路由更近的入口。
3. **生成二维码**：为每个节点拼出 `wireguard://私钥@IP:端口?publickey=对端公钥&address=ipv4/32&reserved=r,g,b&mtu=1280#节点名`，用 CoreImage 生成二维码（放大用最近邻插值保证清晰，自带 4 模块白边）。

## 目录结构

```
project.yml                     XcodeGen 工程定义
WARPQR/
  Info.plist
  Assets.xcassets/AppIcon       App 图标
  Sources/
    WARPQRApp.swift             入口
    AppState.swift              全局状态 + 测速流程
    BatchRegisterModel.swift    批量注册（限速 / 429 重试）
    Models.swift                WARPIdentity / Endpoint / NodeResult
    IdentityStore.swift         identities.json 持久化
    Crypto/Blake2s.swift        纯 Swift BLAKE2s（含 keyed 16 字节）
    Crypto/WireGuardHandshake.swift  Noise 握手包构造
    Net/EndpointCatalog.swift   候选入口池
    Net/EndpointProbe.swift     BSD UDP 握手探测 + 分批并发引擎
    Net/WARPRegistration.swift  Cloudflare 注册接口
    Node/NodeBuilder.swift      wireguard:// 分享链接
    Node/QRCodeRenderer.swift   二维码渲染
    Views/                      Home / Settings / IdentityList / BatchRegister / Probe / Results
Tests/selftest/main.swift       已知答案的密码学 + 握手包自检
.github/workflows/build.yml     macOS runner 编译 ipa
```

## 编译（GitHub Actions）

push 到 `main` 或手动触发 `workflow_dispatch` 即可：

1. 用 `swiftc` 编译并运行 `Tests/selftest/main.swift`（固定向量校验 BLAKE2s / HMAC-KDF / 完整握手包 / URI）。
2. `xcodegen generate` 生成 `WARPQR.xcodeproj`。
3. `xcodebuild build` 无签名编 arm64 的 `WARPQR.app`，打包成 `Payload/` 结构的 `WARPQR.ipa` 作为 artifact 上传。

## 注意

- 二维码 / `wireguard://` 链接里有身份的私钥，不要公开分享；一个身份建议只在一台设备上同时使用。
- 免费 WARP 出口 IP 是共享的，部分网站可能触发验证码或风控，别用于银行、政务、单位内网等敏感场景。
- 注册接口按来源 IP 限频，批量注册不要高频狂点；身份只在本地保存（Application Support/WARPQR/identities.json）。