Gopurr 0.6.131 继续收紧 Android VPN 常驻通知：按钮更矮、速率不再截断。

- Android 通知：右侧竖排按钮由 36dp 压到 30dp 高，双按钮时通知更高占比的空白消除；实时速率改为箭头加数值一行显示，不再被左侧窄列截断（读屏仍播报完整的下载／上传）；系统模板上下内边距以负边距部分抵消，应用名行下方与卡片底部更紧凑。

下载：

- macOS 12 及以上 Apple Silicon：`gopurr-0.6.131-arm64.dmg`。
- Windows 10 1809 及以上／Windows 11 x64：`gopurr-setup-0.6.131-amd64.exe`。
- Android 9 及以上 ARM64：`gopurr-0.6.131-android-arm64-v8a.apk`。

也可在应用内检查更新。

发布包暂未配置 Apple Developer ID／公证及 Windows Authenticode 证书，系统可能提示无法验证开发者。请从本仓库下载，并通过 SHA256SUMS 核对文件。Android 正式 APK 沿用固定证书，可覆盖已有正式版本。
