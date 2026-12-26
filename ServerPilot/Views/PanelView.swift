import SwiftUI
import UIKit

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
                    Button("重试") {
                        attempt += 1
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在建立 SSH 隧道…")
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
                        Label("后退", systemImage: "chevron.backward")
                    }
                    .disabled(!web.canGoBack)

                    Button {
                        web.goForward()
                    } label: {
                        Label("前进", systemImage: "chevron.forward")
                    }
                    .disabled(!web.canGoForward)

                    Button {
                        web.reload()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }

                    if let url {
                        Button {
                            UIPasteboard.general.string = url.absoluteString
                        } label: {
                            Label("复制地址", systemImage: "link")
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
            if let target = panel.url(host: host, localPort: nil) {
                url = target
            } else {
                errorMessage = "无法生成面板地址，请检查服务器地址。"
            }

        case .tunnel:
            url = nil

            do {
                let newForward = try await controller.startForward(remotePort: panel.remotePort ?? 0)
                if Task.isCancelled {
                    return
                }
                guard let target = panel.url(host: host, localPort: newForward.localPort) else {
                    errorMessage = "无法生成隧道地址。"
                    return
                }
                url = target
            } catch {
                errorMessage = error.localizedDescription
            }

        case .customURL:
            if let target = panel.url(host: host, localPort: nil) {
                url = target
            } else {
                errorMessage = "自定义 URL 无效，请编辑面板。"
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
            Button("重试") {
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
