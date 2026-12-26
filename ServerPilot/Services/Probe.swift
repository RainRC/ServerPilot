import Foundation

enum ProbeScript {
    static func build(host: Host) -> String {
        let services = host.services.map(shellQuote).joined(separator: " ")
        let serviceList = services.isEmpty ? "''" : services
        let checkLines = host.checks.map { check in
            "probe_check \(shellQuote(check.name)) \(shellQuote(check.url))"
        }.joined(separator: "\n")

        var script = """
        export LC_ALL=C
        printf 'BEGIN\\n'
        cpu1=$(awk '/^cpu /{total=0; for(i=2;i<=9;i++) total+=$i; print total, $5+$6}' /proc/stat 2>/dev/null)
        sleep 0.5
        cpu2=$(awk '/^cpu /{total=0; for(i=2;i<=9;i++) total+=$i; print total, $5+$6}' /proc/stat 2>/dev/null)
        printf '%s\\n%s\\n' "$cpu1" "$cpu2" | awk 'NR==1{total1=$1; idle1=$2} NR==2{total2=$1; idle2=$2} END{dt=total2-total1; di=idle2-idle1; if(dt>0){printf "cpu_percent=%.1f\\n", (dt-di)*100/dt} else {printf "cpu_percent=0.0\\n"}}'
        printf 'hostname=%s\\n' "$(hostname 2>/dev/null)"
        printf 'kernel=%s\\n' "$(uname -r 2>/dev/null)"
        awk '{print "uptime_seconds="$1}' /proc/uptime 2>/dev/null
        awk '{print "load1="$1; print "load5="$2; print "load15="$3}' /proc/loadavg 2>/dev/null
        awk '/^MemTotal:/{print "mem_total_kb="$2} /^MemFree:/{print "mem_free_kb="$2} /^MemAvailable:/{print "mem_available_kb="$2} /^SwapTotal:/{print "swap_total_kb="$2} /^SwapFree:/{print "swap_free_kb="$2}' /proc/meminfo 2>/dev/null
        df -Pk / 2>/dev/null | awk 'NR==2 {print "disk_total_kb="$2; print "disk_used_kb="$3; print "disk_avail_kb="$4; print "disk_percent="$5}'
        for s in \(serviceList); do
          state=$(systemctl is-active "$s" 2>/dev/null || true)
          [ -n "$state" ] && printf 'service|%s|%s\\n' "$s" "$state"
        done
        if command -v docker >/dev/null 2>&1; then
          docker ps -a --format '{{.Names}}|{{.State}}|{{.Status}}|{{.Image}}' 2>/dev/null | head -n 40 | while IFS='|' read -r n s st img; do
            [ -n "$n" ] && printf 'container|%s|%s|%s|%s\\n' "$n" "$s" "$st" "$img"
          done
        fi
        probe_check() {
          name="$1"; url="$2"
          code="000"
          if command -v curl >/dev/null 2>&1; then
            code=$(curl -s -o /dev/null -m 2 -w '%{http_code}' "$url" 2>/dev/null || true)
          fi
          [ -z "$code" ] && code="000"
          printf 'check|%s|%s\\n' "$name" "$code"
        }
        """

        if !checkLines.isEmpty {
            script += "\n" + checkLines
        }

        script += """

        if command -v docker >/dev/null 2>&1; then
          docker ps --format '{{.Names}}' 2>/dev/null | head -n 8 | while read -r c; do
            n=$(docker logs --tail 200 "$c" 2>&1 | grep -cE 'database is locked|QueuePool limit' || true)
            [ "${n:-0}" -gt 0 ] && printf 'warn|%s|database/QueuePool|%s\\n' "$c" "$n"
          done
        fi
        """

        script += "\nprintf 'END\\n'\n"
        return script
    }

    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

enum ProbeParser {
    static func parse(
        _ output: String,
        exitCode: Int32?,
        stderr: String,
        duration: TimeInterval,
        timedOut: Bool
    ) -> ServerStatus {
        var status = ServerStatus()
        status.capturedAt = Date()
        status.exitCode = exitCode
        status.stderr = stderr
        status.duration = duration
        status.timedOut = timedOut
        status.rawOutput = output

        var memFree: Int?
        var memAvailable: Int?

        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line == "BEGIN" || line == "END" {
                continue
            }

            if line.hasPrefix("service|") {
                let parts = line.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 3 {
                    status.services.append(ServiceStatus(name: parts[1], state: parts[2]))
                }
            } else if line.hasPrefix("container|") {
                let parts = line.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 5 {
                    status.containers.append(
                        ContainerStatus(name: parts[1], state: parts[2], status: parts[3], image: parts[4])
                    )
                }
            } else if line.hasPrefix("check|") {
                let parts = line.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 3 {
                    status.checks.append(CheckStatus(name: parts[1], code: Int(parts[2]) ?? 0))
                }
            } else if line.hasPrefix("warn|") {
                let parts = line.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 4 {
                    status.warnings.append(
                        WarningItem(container: parts[1], kind: parts[2], count: Int(parts[3]) ?? 0)
                    )
                }
            } else if let equals = line.firstIndex(of: "=") {
                let key = String(line[..<equals])
                let value = String(line[line.index(after: equals)...])
                switch key {
                case "hostname":
                    status.hostname = value
                case "kernel":
                    status.kernel = value
                case "uptime_seconds":
                    status.uptimeSeconds = Double(value) ?? 0
                case "load1":
                    status.load1 = Double(value) ?? 0
                case "load5":
                    status.load5 = Double(value) ?? 0
                case "load15":
                    status.load15 = Double(value) ?? 0
                case "cpu_percent":
                    status.cpuPercent = Double(value) ?? 0
                case "mem_total_kb":
                    status.memTotalKB = Int(value) ?? 0
                case "mem_free_kb":
                    memFree = Int(value)
                case "mem_available_kb":
                    memAvailable = Int(value)
                case "swap_total_kb":
                    status.swapTotalKB = Int(value) ?? 0
                case "swap_free_kb":
                    status.swapFreeKB = Int(value) ?? 0
                case "disk_total_kb":
                    status.diskTotalKB = Int(value) ?? 0
                case "disk_used_kb":
                    status.diskUsedKB = Int(value) ?? 0
                case "disk_avail_kb":
                    status.diskAvailKB = Int(value) ?? 0
                case "disk_percent":
                    status.diskPercent = Int(value.replacingOccurrences(of: "%", with: "")) ?? 0
                default:
                    break
                }
            }
        }

        status.memFreeKB = memFree ?? 0
        status.memAvailableKB = memAvailable ?? memFree ?? 0
        return status
    }
}
