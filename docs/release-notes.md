Gopurr 0.6.132 升级界面运行时到 NSH 0.10.0，桌面与移动端绘制更稳定。

- 界面运行时升级到 NSH 0.10.0（`138a434`），同步 macOS、Windows 与 Android 嵌入 SDK、Windows 宿主 Rust 依赖及下载校验和。
- 适配 0.10 更严格的样式校验：修正桌面画布、概览连接卡、组网卡和移动端连接卡的径向光晕位置，并补齐严格类型检查下的代理列表边界；重新核对 1060×720、840×560、390×844 的浅色、深色实际截图。
- NSH 0.10.0 的 updater 新能力（扩展包更新、OTA 宿主画像校验、多语言发行说明回退与 macOS 应用替换修复）不改变 Gopurr 现有的签名更新流程，升级与数据保留路径保持兼容。
- 源码新增 Linux GTK 桌面预览（`make native-linux`）：可导入并切换订阅、策略组与模式，支持托盘、GSettings／Plasma 6 系统代理和可选的 systemd TUN 服务。该预览不含安装包，也不包含 NSH 编辑器、组网界面与应用内更新。

下载：

- macOS 12 及以上 Apple Silicon：`gopurr-0.6.132-arm64.dmg`。
- Windows 10 1809 及以上／Windows 11 x64：`gopurr-setup-0.6.132-amd64.exe`。
- Android 9 及以上 ARM64：`gopurr-0.6.132-android-arm64-v8a.apk`。

也可在应用内检查更新。

发布包暂未配置 Apple Developer ID／公证及 Windows Authenticode 证书，系统可能提示无法验证开发者。请从本仓库下载，并通过 SHA256SUMS 核对文件。Android 正式 APK 沿用固定证书，可覆盖已有正式版本。
