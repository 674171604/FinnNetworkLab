# Finn Network Lab — GitHub 自动构建 DMG

本包包含原生 Xcode 工程 `FinnNetworkLab.xcodeproj`，本地无需 XcodeGen。

1. 在 GitHub 新建一个**私有**仓库，例如 `FinnNetworkLab`。
2. 把本文件夹 **FinnNetworkLab 内的全部内容** 上传至仓库根目录，包含隐藏目录 `.github/workflows`。
3. 在仓库的 **Actions → Build macOS DMG → Run workflow** 启动构建。
4. 构建成功后在该工作流运行页面的 **Artifacts** 下载 `FinnNetworkLab-macOS-DMG`，解压获得 DMG。
5. 双击 DMG，拖入 Applications。由于未签名及公证，macOS 可能阻止打开；在系统设置 → 隐私与安全性检查后决定是否允许。

**重要限制**：此处无法运行 macOS Xcode；自动构建可能因现有 Swift 源码编译错误而失败。失败时从 Actions 日志中复制首个 `error:` 及上下文，以便修复。此构建采用 `CODE_SIGNING_ALLOWED=NO`，是未签名测试包，不适合公开分发。GitHub macOS runner 版本为 macos-15，无法据此保证 macOS 27 液态玻璃表现。项目的 SwiftUI 玻璃效果有版本可用性判断。
