# ServerPilot

原生 SwiftUI iOS App，用于通过 SSH 查看服务器状态、打开应用面板、建立本地端口转发和执行快捷操作。最低系统 iOS 27，使用 GitHub Actions（`xcode-27` runner）构建。

## 功能

- 服务器列表：密码或 App 生成的 Ed25519 密钥；首次连接采用 TOFU 并固定主机指纹。
- 状态仪表盘：运行时间、负载、内存/Swap、磁盘、systemd 服务、Docker 容器、本机 HTTP 健康检查、日志告警。
- 快捷操作：重启 AstrBot / NapCat / 照片墙 / DSH / nginx / mihomo、同步文档站、发布 Pages、重建班级概览等；带确认、超时、退出码和输出。
- 自定义命令：任意 SSH 命令。
- 面板：AstrBot、NapCat、WorkBuddy、DSH、文档站、照片墙、班级概览。应用面板通过 App 内本地端口转发访问；文档站/照片墙/班级概览直连 80。
- 终端：SwiftTerm + SSH shell，支持 PTY 尺寸变化和快捷按键。
- 所有密码/私钥只存本机钥匙串；App 不保存服务器明文密码到文件。

## 本地构建

```bash
brew install xcodegen
xcodegen generate
open ServerPilot.xcodeproj
```

或者直接用 GitHub Actions：push 到 `main` 后，在 Actions 运行记录里下载 `ServerPilot-unsigned-ipa` 产物。

> CI 产出的是**未签名 IPA**，需要用你自己的证书/描述文件重签后安装。签名与分发方式由使用者负责。

## 项目结构

```
ServerPilot/
  App/              应用入口、服务器列表
  Models/           Host / Panel / Action / 探针结果
  Services/         Keychain、HostStore、ConnectionController、探针
  Services/SSH/     NIOSSH 连接、exec、shell、端口转发
  Views/            仪表盘、操作、面板、终端、设置
  Resources/        Info.plist、Assets.xcassets
project.yml         XcodeGen 配置
```

## 依赖

- [swift-nio-ssh](https://github.com/apple/swift-nio-ssh) 0.15.5
- [swift-nio](https://github.com/apple/swift-nio)
- [swift-crypto](https://github.com/apple/swift-crypto)
- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) 1.99.6

## 安全说明

- 主机指纹首次连接时信任并保存；之后不匹配会直接拒绝连接。
- 面板 HTTP 访问依赖 `NSAllowsArbitraryLoadsInWebContent`，仅作用于 WKWebView。
- 建议服务器 SSH 只允许密钥登录，并关闭 6185/6099 等端口的公网访问（可先用 App 隧道验证）。
- 不要把服务器密码、token 或 `.env` 提交到本仓库。
