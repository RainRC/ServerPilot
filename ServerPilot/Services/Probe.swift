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
        root_dev=$(df -PTk / 2>/dev/null | awk 'NR==2{print $1}')
        root_kname=$(lsblk -no KNAME "$root_dev" 2>/dev/null | head -n 1)
        [ -z "$root_kname" ] && root_kname=${root_dev#/dev/}
        cpu1=$(awk '/^cpu /{print $2"|"$3"|"$4"|"$5"|"$6"|"$7"|"$8"|"$9}' /proc/stat 2>/dev/null)
        disk1=$(awk -v dev="$root_kname" '$3==dev{print $4"|"$6"|"$7"|"$8"|"$10"|"$11}' /proc/diskstats 2>/dev/null)
        sed 's/^ *//' /proc/net/dev 2>/dev/null | awk -F'[: ]+' 'NR>2 {print "net1|"$1"|"$2"|"$10"|"$3"|"$11"|"$4"|"$12"|"$5"|"$13}'
        sleep 0.5
        cpu2=$(awk '/^cpu /{print $2"|"$3"|"$4"|"$5"|"$6"|"$7"|"$8"|"$9}' /proc/stat 2>/dev/null)
        disk2=$(awk -v dev="$root_kname" '$3==dev{print $4"|"$6"|"$7"|"$8"|"$10"|"$11}' /proc/diskstats 2>/dev/null)
        sed 's/^ *//' /proc/net/dev 2>/dev/null | awk -F'[: ]+' 'NR>2 {print "net2|"$1"|"$2"|"$10"|"$3"|"$11"|"$4"|"$12"|"$5"|"$13}'
        printf 'cpu1|%s\\n' "$cpu1"
        printf 'cpu2|%s\\n' "$cpu2"
        printf 'disk1|%s\\n' "$disk1"
        printf 'disk2|%s\\n' "$disk2"
        awk '/^Tcp:/{if(++n==2){print "tcp|"$13"|"$6"|"$7"|"$8}}' /proc/net/snmp 2>/dev/null
        ip -o -4 addr show scope global 2>/dev/null | awk '{print "netaddr|"$2"|"$4}'
        df -PTk 2>/dev/null | tail -n +2 | while read -r fs type size used avail cap mount; do
          case "$fs" in
            /dev/*|overlay) printf 'disk|%s|%s|%s|%s|%s|%s|%s\\n' "$fs" "$type" "$size" "$used" "$avail" "$cap" "$mount" ;;
          esac
        done
        awk '/^PRETTY_NAME=/{sub(/^PRETTY_NAME=/,""); gsub(/"/,""); print "os="$0}' /etc/os-release 2>/dev/null
        printf 'cpu_cores=%s\\n' "$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null)"
        awk '/^Cached:/{cached=$2} /^SReclaimable:/{sreclaim=$2} /^Buffers:/{buffers=$2} END{print "mem_cached_kb="cached+sreclaim; print "mem_buffers_kb="buffers}' /proc/meminfo 2>/dev/null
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
        var cpu1: [Double] = []
        var cpu2: [Double] = []
        var disk1: [Double] = []
        var disk2: [Double] = []
        var net1: [String: [Double]] = [:]
        var net2: [String: [Double]] = [:]
        var netAddress: [String: String] = [:]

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
            } else if line.hasPrefix("cpu1|") {
                let parts = line.split(separator: "|", maxSplits: 8, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 9 {
                    cpu1 = parts[1...8].compactMap { Double($0) }
                }
            } else if line.hasPrefix("cpu2|") {
                let parts = line.split(separator: "|", maxSplits: 8, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 9 {
                    cpu2 = parts[1...8].compactMap { Double($0) }
                }
            } else if line.hasPrefix("disk1|") {
                let parts = line.split(separator: "|", maxSplits: 6, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 7 {
                    disk1 = parts[1...6].compactMap { Double($0) }
                }
            } else if line.hasPrefix("disk2|") {
                let parts = line.split(separator: "|", maxSplits: 6, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 7 {
                    disk2 = parts[1...6].compactMap { Double($0) }
                }
            } else if line.hasPrefix("net1|") {
                let parts = line.split(separator: "|", maxSplits: 9, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 10 {
                    let values = parts[2...9].compactMap { Double($0) }
                    if values.count == 8 {
                        net1[parts[1]] = values
                    }
                }
            } else if line.hasPrefix("net2|") {
                let parts = line.split(separator: "|", maxSplits: 9, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 10 {
                    let values = parts[2...9].compactMap { Double($0) }
                    if values.count == 8 {
                        net2[parts[1]] = values
                    }
                }
            } else if line.hasPrefix("tcp|") {
                let parts = line.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 5 {
                    status.networkRetrans = Int(parts[1]) ?? 0
                    status.networkActiveOpens = Int(parts[2]) ?? 0
                    status.networkPassiveOpens = Int(parts[3]) ?? 0
                    status.networkFailedAttempts = Int(parts[4]) ?? 0
                }
            } else if line.hasPrefix("netaddr|") {
                let parts = line.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 3 {
                    netAddress[parts[1]] = parts[2]
                }
            } else if line.hasPrefix("disk|") {
                let parts = line.split(separator: "|", maxSplits: 7, omittingEmptySubsequences: false).map(String.init)
                if parts.count == 8 {
                    let size = Int(parts[3]) ?? 0
                    let used = Int(parts[4]) ?? 0
                    let avail = Int(parts[5]) ?? 0
                    let cap = Double(parts[6].replacingOccurrences(of: "%", with: "")) ?? 0
                    let mount = parts[7]
                    status.diskDevices.append(
                        DiskStatus(
                            device: parts[1],
                            mountPoint: mount,
                            filesystem: parts[2],
                            sizeKB: size,
                            usedKB: used,
                            availKB: avail,
                            usedPercent: min(1, max(0, cap / 100)),
                            isRoot: mount == "/"
                        )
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
                case "os":
                    status.osName = value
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
                case "cpu_cores":
                    status.cpuCores = Int(value) ?? 0
                case "mem_total_kb":
                    status.memTotalKB = Int(value) ?? 0
                case "mem_free_kb":
                    memFree = Int(value)
                case "mem_available_kb":
                    memAvailable = Int(value)
                case "mem_cached_kb":
                    status.memCachedKB = Int(value) ?? 0
                case "mem_buffers_kb":
                    status.memBuffersKB = Int(value) ?? 0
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

        let sampleInterval = 0.5

        if cpu1.count == 8, cpu2.count == 8 {
            let total1 = cpu1.reduce(0, +)
            let total2 = cpu2.reduce(0, +)
            let delta = total2 - total1
            if delta > 0 {
                status.cpuUser = max(0, (cpu2[0] - cpu1[0]) / delta * 100)
                status.cpuNice = max(0, (cpu2[1] - cpu1[1]) / delta * 100)
                status.cpuSystem = max(0, (cpu2[2] - cpu1[2]) / delta * 100)
                status.cpuIdle = max(0, (cpu2[3] - cpu1[3]) / delta * 100)
                status.cpuIowait = max(0, (cpu2[4] - cpu1[4]) / delta * 100)
                status.cpuSteal = max(0, (cpu2[7] - cpu1[7]) / delta * 100)
                status.cpuPercent = max(0, 100 - status.cpuIdle - status.cpuIowait)
            }
        }

        if disk1.count == 6, disk2.count == 6 {
            let reads = max(0, disk2[0] - disk1[0])
            let readSectors = max(0, disk2[1] - disk1[1])
            let readTime = max(0, disk2[2] - disk1[2])
            let writes = max(0, disk2[3] - disk1[3])
            let writeSectors = max(0, disk2[4] - disk1[4])
            let writeTime = max(0, disk2[5] - disk1[5])
            status.diskReadBytesPerSec = readSectors * 512 / sampleInterval
            status.diskWriteBytesPerSec = writeSectors * 512 / sampleInterval
            status.diskReadIOPS = reads / sampleInterval
            status.diskWriteIOPS = writes / sampleInterval
            status.diskReadWaitMS = reads > 0 ? readTime / reads : 0
            status.diskWriteWaitMS = writes > 0 ? writeTime / writes : 0
            status.diskReadTotalBytes = disk2[1] * 512
            status.diskWriteTotalBytes = disk2[4] * 512
        }

        for (name, current) in net2 {
            guard let previous = net1[name], current.count == 8, previous.count == 8 else {
                continue
            }
            let rxRate = max(0, (current[0] - previous[0]) / sampleInterval)
            let txRate = max(0, (current[1] - previous[1]) / sampleInterval)
            status.network.append(
                NetworkInterfaceStatus(
                    name: name,
                    address: netAddress[name] ?? "",
                    rxBytes: Int64(current[0]),
                    txBytes: Int64(current[1]),
                    rxRate: rxRate,
                    txRate: txRate,
                    rxPackets: Int64(current[2]),
                    txPackets: Int64(current[3]),
                    rxErrors: Int64(current[4]),
                    txErrors: Int64(current[5]),
                    rxDrops: Int64(current[6]),
                    txDrops: Int64(current[7])
                )
            )
        }

        status.network.sort { lhs, rhs in
            if lhs.name == "lo" { return false }
            if rhs.name == "lo" { return true }
            return (lhs.rxBytes + lhs.txBytes) > (rhs.rxBytes + rhs.txBytes)
        }

        status.diskDevices.sort { lhs, rhs in
            if lhs.isRoot != rhs.isRoot { return lhs.isRoot }
            let lhsOverlay = lhs.device == "overlay"
            let rhsOverlay = rhs.device == "overlay"
            if lhsOverlay != rhsOverlay { return !lhsOverlay }
            return lhs.mountPoint < rhs.mountPoint
        }

        return status
    }
}
