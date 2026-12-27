import SwiftUI
import Foundation
import UIKit

struct FileBrowserView: View {
    let host: Host
    let controller: ConnectionController

    @State private var currentPath = "/"
    @State private var entries: [FileEntry] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var reloadToken = 0
    @State private var selectedFile: FileEntry?

    var body: some View {
        List {
            Section {
                if let parent = FileBrowserParser.parent(of: currentPath) {
                    Button {
                        currentPath = parent
                    } label: {
                        Label(L("上一级"), systemImage: "arrow.up")
                    }
                    .buttonStyle(.plain)
                }

                if isLoading && entries.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(L("正在读取…"))
                            .foregroundStyle(.secondary)
                    }
                }

                if let errorMessage {
                    Label(L(errorMessage), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Button(L("重试")) {
                        reloadToken += 1
                    }
                }

                ForEach(entries) { entry in
                    Button {
                        if entry.isDirectory {
                            currentPath = entry.path
                        } else {
                            selectedFile = entry
                        }
                    } label: {
                        FileRow(entry: entry)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(currentPath)
                    .font(.caption.monospaced())
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textCase(nil)
            } footer: {
                if isLoading && !entries.isEmpty {
                    Text(L("正在刷新…"))
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await loadDirectory()
        }
        .task(id: "\(currentPath)#\(reloadToken)") {
            await loadDirectory()
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    currentPath = homePath
                } label: {
                    Image(systemName: "house")
                }
                .accessibilityLabel(L("主目录"))

                Button {
                    reloadToken += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel(L("刷新"))
            }
        }
        .sheet(item: $selectedFile) { entry in
            FilePreviewView(host: host, controller: controller, entry: entry)
        }
    }

    private var homePath: String {
        host.username == "root" ? "/root" : "/home/\(host.username)"
    }

    private func sanitize(_ text: String) -> String {
        PrivacySanitizer.sanitize(
            text,
            hostname: host.hostname,
            serverHostname: controller.status?.hostname ?? ""
        )
    }

    @MainActor
    private func loadDirectory() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let result = try await controller.run(
                FileBrowserScript.list(path: currentPath),
                timeout: 30
            )
            if result.timedOut {
                errorMessage = "读取目录超时。"
                entries = []
                return
            }
            if let exitCode = result.exitCode, exitCode != 0 {
                let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                errorMessage = sanitize(message.isEmpty ? "无法读取目录。" : message)
                entries = []
                return
            }
            entries = FileBrowserParser.parseListing(result.stdout, base: currentPath)
            if result.truncated {
                errorMessage = "目录条目过多，仅显示前一部分。"
            }
        } catch {
            errorMessage = sanitize(error.localizedDescription)
            entries = []
        }
    }
}

private struct FileRow: View {
    let entry: FileEntry

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(entry.isDirectory ? Color.accentColor : Color.secondary)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 8) {
                    if !entry.isDirectory {
                        Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                    }
                    if let modified = entry.modified {
                        Text(
                            modified.formatted(
                                .dateTime
                                    .year()
                                    .month()
                                    .day()
                                    .locale(LanguageStore.shared.language.locale)
                            )
                        )
                    }
                    if let target = entry.linkTarget {
                        Text("→ \(target)")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var icon: String {
        if entry.isSymlink { return "link" }
        return entry.isDirectory ? "folder.fill" : "doc.text"
    }
}

struct FilePreviewView: View {
    let host: Host
    let controller: ConnectionController
    let entry: FileEntry

    @Environment(\.dismiss) private var dismiss
    @State private var content: String?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var fileSize: Int64 = 0
    @State private var isTruncated = false
    @State private var isBinary = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isLoading {
                        ProgressView(L("正在读取文件…"))
                    } else if let errorMessage {
                        Label(L(errorMessage), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    } else if isBinary {
                        Label(L("二进制文件，暂不支持预览。"), systemImage: "doc.questionmark")
                            .foregroundStyle(.secondary)
                    } else if let content {
                        if fileSize > Int64(FileBrowserScript.previewLimit) || isTruncated {
                            Text(L("文件大小 %@，仅显示前 256 KB。", ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(content.isEmpty ? L("（空文件）") : content)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle(entry.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let content {
                        Button {
                            UIPasteboard.general.string = content
                        } label: {
                            Label(L("复制"), systemImage: "doc.on.doc")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) {
                        dismiss()
                    }
                }
            }
        }
        .task {
            await load()
        }
    }

    private func sanitize(_ text: String) -> String {
        PrivacySanitizer.sanitize(
            text,
            hostname: host.hostname,
            serverHostname: controller.status?.hostname ?? ""
        )
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let result = try await controller.run(
                FileBrowserScript.preview(path: entry.path),
                timeout: 30,
                maxBytes: 512 * 1024
            )
            if result.timedOut {
                errorMessage = "读取文件超时。"
                return
            }
            if let exitCode = result.exitCode, exitCode != 0 {
                let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                errorMessage = sanitize(message.isEmpty ? "无法读取文件。" : message)
                return
            }
            let parsed = FileBrowserParser.parsePreview(result.stdout)
            fileSize = parsed.size
            isTruncated = result.truncated || parsed.size > Int64(FileBrowserScript.previewLimit)
            guard let data = parsed.data else {
                errorMessage = "无法解析文件内容。"
                return
            }
            if data.contains(0) {
                isBinary = true
                return
            }
            if let text = String(data: data, encoding: .utf8) {
                content = text
            } else {
                isBinary = true
            }
        } catch {
            errorMessage = sanitize(error.localizedDescription)
        }
    }
}
