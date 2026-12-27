import Foundation

struct FileEntry: Identifiable, Hashable, Sendable {
    let name: String
    let path: String
    let isDirectory: Bool
    let isSymlink: Bool
    let size: Int64
    let modified: Date?
    let linkTarget: String?

    var id: String { path }
}

struct FilePreviewData: Sendable {
    let size: Int64
    let data: Data?
}

enum FileBrowserScript {
    static let previewLimit = 256 * 1024

    static func list(path: String) -> String {
        let p = shellQuote(path)
        return """
        p=\(p)
        cd -- "$p" 2>/dev/null || { printf '无法打开目录\\n' >&2; exit 2; }
        for entry in * .[!.]* ..?*; do
          [ -e "$entry" ] || [ -L "$entry" ] || continue
          type=f
          target_type=
          if [ -d "$entry" ]; then type=d; fi
          if [ -L "$entry" ]; then
            type=l
            if [ -d "$entry" ]; then target_type=d; else target_type=f; fi
          fi
          size=$(stat -c %s -- "$entry" 2>/dev/null || echo 0)
          mtime=$(stat -c %Y -- "$entry" 2>/dev/null || echo 0)
          target=
          if [ -L "$entry" ]; then target=$(readlink -- "$entry" 2>/dev/null); fi
          printf '%s\\037%s\\037%s\\037%s\\037%s\\037%s\\n' "$type" "$target_type" "$entry" "$size" "$mtime" "$target"
        done
        """
    }

    static func preview(path: String) -> String {
        let p = shellQuote(path)
        return """
        p=\(p)
        if [ -d "$p" ]; then printf '这是一个目录\\n' >&2; exit 2; fi
        if [ ! -f "$p" ]; then printf '不是普通文件\\n' >&2; exit 2; fi
        if [ ! -r "$p" ]; then printf '没有读取权限\\n' >&2; exit 2; fi
        size=$(stat -c %s -- "$p" 2>/dev/null || echo 0)
        printf 'SIZE:%s\\n' "$size"
        head -c \(previewLimit) -- "$p" 2>/dev/null | base64
        """
    }

    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

enum FileBrowserParser {
    static func parseListing(_ output: String, base: String) -> [FileEntry] {
        let entries = output.split(separator: "\n", omittingEmptySubsequences: true).compactMap { rawLine -> FileEntry? in
            let fields = rawLine.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 6 else { return nil }
            let type = fields[0]
            let targetType = fields[1]
            let name = fields[2]
            let size = Int64(fields[3]) ?? 0
            let mtime = TimeInterval(fields[4]) ?? 0
            let target = fields[5]
            let isSymlink = type == "l"
            let isDirectory = type == "d" || (isSymlink && targetType == "d")
            return FileEntry(
                name: name,
                path: join(base, name),
                isDirectory: isDirectory,
                isSymlink: isSymlink,
                size: size,
                modified: mtime > 0 ? Date(timeIntervalSince1970: mtime) : nil,
                linkTarget: target.isEmpty ? nil : target
            )
        }
        return entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    static func parsePreview(_ output: String) -> FilePreviewData {
        let parts = output.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first, first.hasPrefix("SIZE:") else {
            return FilePreviewData(size: 0, data: nil)
        }
        let size = Int64(String(first.dropFirst(5))) ?? 0
        let base64 = parts.count > 1 ? String(parts[1]) : ""
        let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters)
        return FilePreviewData(size: size, data: data)
    }

    static func join(_ base: String, _ name: String) -> String {
        if base == "/" { return "/" + name }
        if base.hasSuffix("/") { return base + name }
        return base + "/" + name
    }

    static func parent(of path: String) -> String? {
        guard path != "/" else { return nil }
        let parent = (path as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }
}
