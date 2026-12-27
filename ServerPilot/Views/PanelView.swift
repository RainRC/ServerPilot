import SwiftUI
import UIKit
import Foundation

struct PanelView: View {
    let panel: Panel
    let host: Host
    let controller: ConnectionController

    @State private var url: URL?
    @State private var errorMessage: String?
    @State private var attempt = 0
    @State private var web = WebController()

    var body: some View {
        Group {
            if let url {
                PanelWebView(
                    url: url,
                    cacheKey: "\(host.id.uuidString)-\(panel.id.uuidString)",
                    controller: web
                )
                    .overlay(alignment: .top) {
                        if web.isLoading {
                            ProgressView()
                                .padding(8)
                                .background(.regularMaterial, in: Capsule())
                                .padding(.top, 8)
                        }
                    }
                    .overlay {
                        if let error = web.errorMessage {
                            errorOverlay(error)
                        }
                    }
            } else if let errorMessage {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text(sanitize(errorMessage))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(L("重试")) {
                        attempt += 1
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(L("正在建立 SSH 隧道…"))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(panel.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        web.goBack()
                    } label: {
                        Label(L("后退"), systemImage: "chevron.backward")
                    }
                    .disabled(!web.canGoBack)

                    Button {
                        web.goForward()
                    } label: {
                        Label(L("前进"), systemImage: "chevron.forward")
                    }
                    .disabled(!web.canGoForward)

                    Button {
                        web.reload()
                    } label: {
                        Label(L("刷新"), systemImage: "arrow.clockwise")
                    }

                    if let url {
                        Button {
                            UIPasteboard.general.string = url.absoluteString
                        } label: {
                            Label(L("复制地址"), systemImage: "link")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task(id: attempt) {
            await prepare()
        }
    }

    private func prepare() async {
        errorMessage = nil
        web.errorMessage = nil

        switch panel.mode {
        case .publicPort:
            do {
                let dynamicPath = try await resolveDynamicPath()
                if let target = panel.url(host: host, localPort: nil, pathOverride: dynamicPath) {
                    url = target
                } else {
                    errorMessage = L("无法生成面板地址，请检查服务器地址。")
                }
            } catch {
                errorMessage = error.localizedDescription
            }

        case .tunnel:
            url = nil

            do {
                let newForward = try await controller.startForward(remotePort: panel.remotePort ?? 0)
                if Task.isCancelled {
                    return
                }
                let dynamicPath = try await resolveDynamicPath()
                if Task.isCancelled {
                    return
                }
                guard let target = panel.url(
                    host: host,
                    localPort: newForward.localPort,
                    pathOverride: dynamicPath
                ) else {
                    errorMessage = L("无法生成隧道地址。")
                    return
                }
                url = target
            } catch {
                errorMessage = error.localizedDescription
            }

        case .customURL:
            do {
                let dynamicPath = try await resolveDynamicPath()
                if let target = panel.url(host: host, localPort: nil, pathOverride: dynamicPath) {
                    url = target
                } else {
                    errorMessage = L("自定义 URL 无效，请编辑面板。")
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func resolveDynamicPath() async throws -> String? {
        guard let rawCommand = panel.tokenCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawCommand.isEmpty else {
            return nil
        }

        let result = try await controller.run(rawCommand, timeout: 15)
        if result.timedOut {
            throw DynamicURLError.timeout
        }
        let text = result.stdout + "\n" + result.stderr
        guard let urlString = firstURL(in: text),
              let url = URL(string: urlString) else {
            throw DynamicURLError.noURL
        }

        var components = URLComponents()
        components.path = url.path
        components.query = url.query
        return components.string ?? url.path
    }

    private func firstURL(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "https?://[^\\s]+") else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        var value = ns.substring(with: match.range)
        while let last = value.last, ",.;)]".contains(last) {
            value.removeLast()
        }
        return value
    }

    private enum DynamicURLError: LocalizedError {
        case timeout
        case noURL

        var errorDescription: String? {
            switch self {
            case .timeout:
                return L("运行动态地址命令超时。")
            case .noURL:
                return L("无法从命令输出解析动态地址。")
            }
        }
    }

    private func errorOverlay(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text(sanitize(message))
                .font(.footnote)
                .multilineTextAlignment(.center)
            Button(L("重试")) {
                web.reload()
            }
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .padding()
    }

    private func sanitize(_ text: String) -> String {
        let base = PrivacySanitizer.sanitize(
            text,
            hostname: host.hostname,
            serverHostname: controller.status?.hostname ?? ""
        )
        return PrivacySanitizer.sanitize(base, hostname: panelHost)
    }

    private var panelHost: String {
        if case .customURL(let value) = panel.mode,
           let host = URL(string: value)?.host {
            return host
        }
        return ""
    }
}
