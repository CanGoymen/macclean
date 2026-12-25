import AppKit
import ServiceManagement

/// Testler için ev klasörü değiştirilebilir.
let home = ProcessInfo.processInfo.environment["MACCLEAN_HOME"] ?? NSHomeDirectory()

func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchController?

    func applicationDidFinishLaunching(_ note: Notification) {
        _ = LastUsed.shared // kullanım süresi şimdiden sayılmaya başlasın
        notch = NotchController(menu: makeMenu)
    }

    /// Uygulamayı yeniden açmak paneli gösterir.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        notch?.go(.full)
        return false
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let login = menu.addItem(withTitle: "Girişte Başlat", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        let ignored = SmartClean.ignored
        if !ignored.isEmpty {
            let sub = NSMenu()
            for path in ignored {
                let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                let item = sub.addItem(withTitle: "\(name): yeniden öner", action: #selector(suggestAgain), keyEquivalent: "")
                item.target = self
                item.representedObject = path
            }
            menu.addItem(withTitle: "Önerilmeyenler", action: nil, keyEquivalent: "").submenu = sub
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "MacClean'den Çık", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        return menu
    }

    @objc private func suggestAgain(_ m: NSMenuItem) { SmartClean.ignored.removeAll { $0 == m.representedObject as? String } }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
