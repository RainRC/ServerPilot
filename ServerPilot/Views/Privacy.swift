import SwiftUI
import Foundation

/// Partial masking for hostnames and IP addresses.
/// IPv4 `203.0.113.45` becomes `203.xxx.xxx.xxx`.
/// Domain names keep the first label and mask the rest.
enum MaskedHost {
    static func mask(_ host: String) -> String {
        let value = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "***" }
        if value == "127.0.0.1" || value == "0.0.0.0" || value == "::1" {
            return value
        }

        if let octets = ipv4Octets(value) {
            return "\(octets[0]).xxx.xxx.xxx"
        }

        if value.contains(":") {
            let withoutZone = value.split(separator: "%", maxSplits: 1).first.map { String($0) } ?? value
            let first = withoutZone.split(separator: ":", omittingEmptySubsequences: false).first.map { String($0) } ?? ""
            if !first.isEmpty {
                return "\(first):xxxx:xxxx:xxxx:xxxx:xxxx:xxxx:xxxx"
            }
            return "xxxx:xxxx:xxxx:xxxx:xxxx:xxxx:xxxx:xxxx"
        }

        let labels = value.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if labels.count > 1 {
            return ([labels[0]] + Array(repeating: "xxx", count: labels.count - 1)).joined(separator: ".")
        }
        return "xxx"
    }

    static func ipv4Octets(_ value: String) -> [Int]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [Int] = []
        for part in parts {
            guard let number = Int(part), (0...255).contains(number) else { return nil }
            octets.append(number)
        }
        return octets
    }
}

/// Removes sensitive host details from text that is shown without a reveal step,
/// such as command output and error messages.
enum PrivacySanitizer {
    static func sanitize(_ text: String, hostname: String, serverHostname: String = "") -> String {
        guard !text.isEmpty else { return text }
        var result = text

        for value in [hostname, serverHostname] where !value.isEmpty {
            result = result.replacingOccurrences(of: value, with: MaskedHost.mask(value))
        }

        result = replaceIPv4(result)
        result = replaceFingerprints(result)
        result = replaceQueryTokens(result)
        return result
    }

    private static func replaceIPv4(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "\\b(?:\\d{1,3}\\.){3}\\d{1,3}\\b") else {
            return text
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var result = text
        for match in matches.reversed() {
            let value = ns.substring(with: match.range)
            if value == "127.0.0.1" || value == "0.0.0.0" { continue }
            guard let octets = MaskedHost.ipv4Octets(value) else { continue }
            if let range = Range(match.range, in: result) {
                result.replaceSubrange(range, with: "\(octets[0]).xxx.xxx.xxx")
            }
        }
        return result
    }

    private static func replaceFingerprints(_ text: String) -> String {
        text.replacingOccurrences(
            of: "SHA256:[A-Za-z0-9+/=]+",
            with: "SHA256:******",
            options: .regularExpression
        )
    }

    private static func replaceQueryTokens(_ text: String) -> String {
        text.replacingOccurrences(
            of: "(?i)([?&](?:token|key|apikey|api_key|password|passwd|secret)=)[^&\\s]+",
            with: "$1******",
            options: .regularExpression
        )
    }
}

/// A non-interactive masked value. The parent controls `revealed`.
struct PrivacyText: View {
    let text: String
    let revealed: Bool
    var mask: String = "******"
    var font: Font = .body
    var lineLimit: Int? = nil

    var body: some View {
        Text(text.isEmpty ? "—" : (revealed ? text : mask))
            .font(font)
            .lineLimit(lineLimit)
    }
}

/// Tap-to-reveal masked value. Resets to hidden whenever it appears.
struct PrivacyRevealText: View {
    let text: String
    var mask: String = "******"
    var font: Font = .body
    var lineLimit: Int? = nil
    var minimumScaleFactor: CGFloat = 1

    @State private var revealed = false

    var body: some View {
        Text(text.isEmpty ? "—" : (revealed ? text : mask))
            .font(font)
            .lineLimit(lineLimit)
            .minimumScaleFactor(minimumScaleFactor)
            .contentShape(Rectangle())
            .onTapGesture {
                revealed.toggle()
            }
            .onAppear {
                revealed = false
            }
            .accessibilityLabel(revealed ? text : L("已隐藏"))
            .accessibilityHint(L("轻点以显示或隐藏"))
            .accessibilityAddTraits(.isButton)
    }
}
