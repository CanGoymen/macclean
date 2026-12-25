import AppKit

enum Metric { case memory, cpu, gpu }

/// Bellek veya işlemci kullanan bir uygulama (yardımcı işlemleriyle birlikte) ya da tek bir komut satırı işlemi.
struct Usage: Equatable {
    let key: String   // uygulama yolu veya "pid:123"
    let name: String
    let path: String  // .app ya da çalıştırılabilir dosya
    var pids: [pid_t]
    var size: Int64
    var cpu = 0.0     // 1 = tam bir çekirdek
    var gpu = 0.0     // 1 = ekran kartının tamamı

    func value(_ m: Metric) -> Double { m == .memory ? Double(size) : m == .cpu ? cpu : gpu }
    var hostsCommands = false // içinde komut çalışıyor: Terminal'deki sunucu gibi
    var isApp: Bool { path.hasSuffix(".app") }
}

/// İki ölçüm arasındaki farktan CPU ve GPU yüzdesi çıkar.
struct CPUTimes {
    var byPid: [pid_t: UInt64] = [:]
    var gpu: [pid_t: UInt64] = [:]
    var date = mach_absolute_time()
}

enum Processes {
    /// Kapatılınca oturumu bozacak sistem parçaları listeye hiç girmez.
    static func isSystem(_ path: String) -> Bool {
        let allowed = ["/System/Applications/", "/System/Cryptexes/App/", "/System/Volumes/Preboot/Cryptexes/App/"]
        if allowed.contains(where: path.hasPrefix) { return false }
        return ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"].contains(where: path.hasPrefix)
    }

    /// Yolun en dıştaki .app paketi: Chrome'un yardımcıları da Chrome sayılır.
    static func appPath(of path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    /// `mach_absolute_time` biriminin nanosaniye karşılığı.
    private static let nanoseconds: Double = {
        var t = mach_timebase_info()
        mach_timebase_info(&t)
        return Double(t.numer) / Double(t.denom)
    }()

    /// Yalnızca kullanıcının kendi işlemleri: macOS diğerlerinin belleğini zaten okutmaz.
    /// CPU için `previous` bir önceki ölçümdür; `keep` eşiğin altına inse de listede kalır.
    static func top(by metric: Metric = .memory, previous: inout CPUTimes, keep: Set<String> = [],
                    limit: Int = 30, minSize: Int64 = 50_000_000, minCPU: Double = 0.01, minGPU: Double = 0.001) -> [Usage] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard n > 0 else { return [] }
        let own = Bundle.main.bundlePath
        var found: [String: Usage] = [:]
        var times = CPUTimes()
        if metric == .gpu { times.gpu = GPUClients.times() }
        var hosts: Set<String> = []
        let elapsed = Double(times.date &- previous.date)
        for pid in pids.prefix(Int(n)) where pid > 1 && pid != getpid() {
            guard let use = usage(pid), var path = executable(pid) else { continue }
            times.byPid[pid] = use.cpu
            if isSystem(path) {
                // Ör. Safari'nin sekmeleri sistem klasöründe çalışır; sorumlusu Safari'dir.
                guard let owner = responsible(pid), owner != pid, let p = executable(owner), !isSystem(p),
                      appPath(of: p) != nil else { continue }
                path = p
            }
            let app = appPath(of: path)
            guard app != own else { continue }
            if app == nil, let owner = responsible(pid), owner != pid, let p = executable(owner), let host = appPath(of: p) { hosts.insert(host) }
            let key = app ?? "pid:\(pid)"
            if found[key] == nil {
                let shown = app ?? path
                let name = ((shown as NSString).lastPathComponent as NSString)
                found[key] = Usage(key: key, name: app == nil ? name as String : name.deletingPathExtension,
                                   path: shown, pids: [], size: 0)
            }
            found[key]!.pids.append(pid)
            found[key]!.size += use.size
            if let before = previous.byPid[pid], use.cpu > before, elapsed > 0 {
                found[key]!.cpu += Double(use.cpu - before) / elapsed
            }
            if let now = times.gpu[pid], let before = previous.gpu[pid], now > before, elapsed > 0 {
                found[key]!.gpu += Double(now - before) / (elapsed * nanoseconds)
            }
        }
        previous = times
        for host in hosts { found[host]?.hostsCommands = true }
        let all = found.values.filter { keep.contains($0.key) || $0.value(metric) >= (metric == .cpu ? minCPU : metric == .gpu ? minGPU : Double(minSize)) }
        return Array(all.sorted { $0.value(metric) > $1.value(metric) }.prefix(limit))
    }

    /// Önce nazikçe: uygulama kaydedilmemiş belgesini sorabilir. `force` sormadan sonlandırır.
    static func quit(_ u: Usage, force: Bool) {
        let apps = NSWorkspace.shared.runningApplications.filter {
            // Docker gibi asıl uygulaması paketin içinde duranlar da yakalansın.
            u.isApp && $0.activationPolicy != .prohibited && appPath(of: ($0.bundleURL?.path ?? "") + "/") == u.path
        }
        for app in apps { _ = force ? app.forceTerminate() : app.terminate() }
        guard force || apps.isEmpty else { return }
        // Liste eskimiş olabilir: numara başka bir işleme geçtiyse dokunma.
        for pid in u.pids where stillOwns(pid, u) { kill(pid, force ? SIGKILL : SIGTERM) }
    }

    private static func stillOwns(_ pid: pid_t, _ u: Usage) -> Bool {
        guard let path = executable(pid) else { return false }
        return u.isApp ? appPath(of: path) == u.path : path == u.path
    }

    /// Bellek ve toplam CPU süresi; süre `mach_absolute_time` birimindedir.
    private static func usage(_ pid: pid_t) -> (size: Int64, cpu: UInt64)? {
        var info = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? (Int64(info.ri_phys_footprint), info.ri_user_time + info.ri_system_time) : nil
    }

    private static func executable(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    /// Etkinlik Monitörü'nün de kullandığı eşleme. Belgelenmemiş; bulunamazsa atlanır.
    private static let responsibility: (@convention(c) (pid_t) -> pid_t)? = {
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(f, to: (@convention(c) (pid_t) -> pid_t).self)
    }()
    private static func responsible(_ pid: pid_t) -> pid_t? {
        guard let p = responsibility?(pid), p > 0 else { return nil }
        return p
    }
}
