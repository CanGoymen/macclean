import AppKit

/// Uygulamaların en son ne zaman kullanıldığını tutar. Yalnızca "öne geldi" bildirimlerini dinler,
/// zamanlayıcısı yoktur. Süre Mac uykudayken ilerlemez; MacClean açılmadan öncesi bilinmez.
final class LastUsed {
    static let shared = LastUsed()
    private var times: [String: TimeInterval] = [:]
    private let start = ProcessInfo.processInfo.systemUptime

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification,
                     NSWorkspace.didLaunchApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let path = SmartClean.path(of: app) else { return }
                self?.times[path] = ProcessInfo.processInfo.systemUptime
            }
        }
    }

    func idle(_ path: String) -> TimeInterval { ProcessInfo.processInfo.systemUptime - (times[path] ?? start) }
}

/// Kullanılmadığı halde yük bindiren uygulamaları önerir. Hiçbirini kendiliğinden kapatmaz.
enum SmartClean {
    static let minIdle: TimeInterval = 3600, minSize: Int64 = 500_000_000, minCPU = 0.05
    private static let ignoredKey = "onerilmeyenler"

    static var ignored: [String] {
        get { UserDefaults.standard.stringArray(forKey: ignoredKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: ignoredKey) }
    }

    static func path(of app: NSRunningApplication) -> String? {
        app.bundleURL.map { Processes.appPath(of: $0.path + "/") ?? $0.path }
    }

    /// Dock'ta görünen ve şu an önde olmayan uygulamalar.
    static func candidates() -> Set<String> {
        let apps = NSWorkspace.shared.runningApplications
        let front = apps.first(where: \.isActive).flatMap(path)
        return Set(apps.filter { $0.activationPolicy == .regular }.compactMap(path).filter { $0 != front })
    }

    static func isUnused(_ u: Usage, metric: Metric, idle: TimeInterval, candidates: Set<String>,
                         busy: Set<pid_t>, ignored: [String]) -> Bool {
        candidates.contains(u.key) && idle >= minIdle
            && u.value(metric) >= (metric == .memory ? Double(minSize) : minCPU)
            && !u.hostsCommands && !ignored.contains(u.key) && busy.isDisjoint(with: u.pids)
    }

    static func ago(_ t: TimeInterval) -> String {
        t >= 3600 ? L("\(Int(t / 3600)) saattir kullanılmıyor", "Unused for \(Int(t / 3600)) h")
            : L("\(max(1, Int(t / 60))) dakikadır kullanılmıyor", "Unused for \(max(1, Int(t / 60))) min")
    }
}
