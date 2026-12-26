# ServerPilot

原生 SwiftUI iOS App，用于通过 SSH 查看服务器状态、打开应用面板、建立本地端口转发、执行快捷操作和使用终端。最低系统 iOS 27，使用 GitHub Actions（`xcode-27` runner）构建。

## 功能

- **服务器管理**：密码或 App 生成的 Ed25519 密钥；密码和私钥只保存在本机钥匙串；首次连接采用 TOFU 固定主机密钥指纹。
- **状态仪表盘**：运行时间、负载、CPU 占用、内存/Swap、磁盘、systemd 服务、Docker 容器、本机 HTTP 健康检查和日志告警；支持手动刷新和可配置的轮询周期。
- **快捷操作**：从预设导入，或运行任意自定义命令；带确认、超时、退出码和输出。
- **应用面板**：支持公网地址、App 内 SSH 本地端口转发或自定义 URL；面板支持长按编辑名称/地址、手动添加、删除和排序；WebView 会话会保留以减少重复登录。
- **终端**：SwiftTerm + SSH shell，支持 PTY 尺寸变化和快捷按键。
- **隐私显示**：服务器昵称保持可见；主机名/IP 默认部分打码（如 `47.xxx.xxx.xxx`），主机密钥指纹默认打码，点击即可显示；命令输出和错误信息会自动遮住 IP、主机名和指纹。
- **预设导入**：不内置任何服务器或项目预设；支持从 JSON 文件或 HTTPS URL 导入。

## 预设格式

```json
{
  "version": 1,
  "hosts": [
    {
      "name": "Demo Server",
      "hostname": "example.com",
      "port": 22,
      "username": "root",
      "services": ["nginx", "docker"],
      "checks": [
        { "name": "Web", "url": "http://127.0.0.1:8080/" }
      ],
      "panels": [
        { "title": "Web Panel", "symbol": "globe", "mode": "tunnel", "port": 8080, "path": "/" },
        { "title": "Static Site", "symbol": "book", "mode": "public", "port": 80, "path": "/" },
        { "title": "Custom URL", "symbol": "globe", "mode": "url", "url": "https://example.com/panel/" }
      ],
      "actions": [
        {
          "title": "Restart Web",
          "subtitle": "docker restart web",
          "symbol": "arrow.clockwise",
          "command": "docker restart web",
          "kind": "caution",
          "timeout": 60
        }
      ]
    }
  ]
}
```

- `mode`：`public` 表示直连 `hostname:port`；`tunnel` 表示通过 SSH 转发到服务器上的 `127.0.0.1:port`；`url` 表示直接使用 `url` 字段中的完整地址。
- `kind`：`normal`、`caution`、`danger`。
- 预设不包含密码；导入后需要在服务器编辑页填写密码。
- 导入按 `name` + `hostname` 合并；已有服务器会保留 id、认证方式、密码和主机密钥指纹。
- URL 导入仅支持 HTTPS。预设文件可能包含服务器地址和项目名称，请勿提交到公开仓库。

## 本地构建

```bash
brew install xcodegen
xcodegen generate
open ServerPilot.xcodeproj
```

或者直接用 GitHub Actions：push 到 `main` 后，在 Actions 运行记录里下载未签名 IPA 产物。

> CI 产出的是未签名 IPA，需要用你自己的证书/描述文件重签后安装。签名与分发方式由使用者负责。

## 项目结构

```
ServerPilot/
  App/              应用入口、服务器列表
  Models/           Host / Panel / Action / 探针结果
  Services/         Keychain、HostStore、ConnectionController、探针、预设
  Services/SSH/     NIOSSH 连接、exec、shell、端口转发
  Views/            仪表盘、操作、面板、终端、设置、隐私显示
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
- 预设导入不包含密码；不要将包含服务器地址或项目名称的预设文件提交到仓库。
- 建议服务器 SSH 只允许密钥登录，并关闭应用面板端口的公网访问。
- 不要把服务器密码、token 或 `.env` 提交到本仓库。
