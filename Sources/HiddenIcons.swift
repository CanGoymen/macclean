import AppKit
import ApplicationServices

/// Çentiğin arkasında kalıp macOS'un çizmediği menü çubuğu ikonları.
struct HiddenIcon {
    let element: AXUIElement
    let name: String
    let image: NSImage

    /// Aramalar sırayla yürür; simge önbelleği de bu kuyruğa aittir.
    static let queue = DispatchQueue(label: "tech.curiosity.macclean.icons", qos: .userInitiated)

    private struct Slot { let id: CGWindowID, range: ClosedRange<CGFloat> }

    static var allowed: Bool { AXIsProcessTrusted() }

    static func askPermission() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// macOS'un çizmediği ikon pencerelerinin yatay aralıkları, soldan sağa. İzin gerekmez.
    private static func hiddenSlots(notchMaxX: CGFloat, menuBarY: CGFloat) -> [Slot] {
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w -> Slot? in
            guard w[kCGWindowLayer as String] as? Int == 25,
                  w[kCGWindowIsOnscreen as String] as? Bool != true,
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: dict),
                  abs(r.minY - menuBarY) < 2, r.height < 60, r.width > 4, r.width < 200, r.minX < notchMaxX
            else { return nil }
            return Slot(id: id, range: r.minX...r.maxX)
        }.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    static func count(notchMaxX: CGFloat, menuBarY: CGFloat) -> Int {
        hiddenSlots(notchMaxX: notchMaxX, menuBarY: menuBarY).count
    }

    private struct Candidate {
        let element: AXUIElement, app: NSRunningApplication, midX: CGFloat, texts: [String]
        var hosted: Bool { app.bundleIdentifier == "com.apple.controlcenter" }
    }

    /// Erişilebilirlik izni ister. Uygulamalara tek tek sorduğu için arka planda çağrılmalı.
    ///
    /// macOS 26'da bütün ikonları Denetim Merkezi barındırır ve kendi listesinde de sayar (kapalı
    /// modülleri dahil). Bu yüzden yalnızca gerçekten gizli pencerelere denk gelenler alınır ve
    /// aynı yerde ikonun asıl uygulaması varsa Denetim Merkezi'ne tercih edilir.
    static func find(notchMaxX: CGFloat, menuBarY: CGFloat) -> [HiddenIcon] {
        let slots = hiddenSlots(notchMaxX: notchMaxX, menuBarY: menuBarY)
        guard !slots.isEmpty else { return [] }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.processIdentifier != getpid() }
        let all = apps.flatMap(candidates)
        let glyphs = Glyphs.capture(slots.map(\.id))
        let icons = slots.compactMap { slot -> HiddenIcon? in
            let here = all.filter { slot.range.contains($0.midX) }
            guard let best = here.first(where: { !$0.hosted }) ?? here.first else { return nil }
            let base = icon(for: best, apps: apps)
            return HiddenIcon(element: base.element, name: base.name, image: glyphs[slot.id] ?? base.image)
        }
        if CommandLine.arguments.contains("--ikon-raporu") { report(slots, glyphs, all, icons) }
        return icons
    }

    private static func candidates(_ app: NSRunningApplication) -> [Candidate] {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.3)
        guard let bar = value(root, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let items = value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        return items.compactMap { item in
            guard let p = value(item, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
                  let s = value(item, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
            var point = CGPoint.zero, size = CGSize.zero
            AXValueGetValue(p as! AXValue, .cgPoint, &point)
            AXValueGetValue(s as! AXValue, .cgSize, &size)
            let texts = ["AXIdentifier", kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute]
                .compactMap { value(item, $0) as? String }.filter { !$0.isEmpty }
            return Candidate(element: item, app: app, midX: point.x + size.width / 2, texts: texts)
        }
    }

    private static func icon(for c: Candidate, apps: [NSRunningApplication]) -> HiddenIcon {
        guard c.hosted else {
            return HiddenIcon(element: c.element, name: c.app.localizedName ?? "?", image: smallIcon(c.app.icon))
        }
        // Yalnızca Denetim Merkezi yanıt verdiyse asıl uygulama kimlik veya ad üzerinden aranır.
        if let owner = apps.first(where: { app in
            guard app.bundleIdentifier != c.app.bundleIdentifier else { return false }
            return c.texts.contains { t in
                t == app.localizedName || (app.bundleIdentifier.map { t.contains($0) } ?? false)
            }
        }) {
            return HiddenIcon(element: c.element, name: owner.localizedName ?? "?", image: smallIcon(owner.icon))
        }
        let name = c.texts.last ?? L("Denetim Merkezi", "Control Center")
        return HiddenIcon(element: c.element, name: name, image: symbol(c.texts) ?? smallIcon(c.app.icon))
    }

    /// Apple'ın kendi modülleri (Wi-Fi, ses...) için sistem simgesi.
    private static func symbol(_ texts: [String]) -> NSImage? {
        let t = texts.joined(separator: " ").lowercased()
        let table = [("wifi", "wifi"), ("wi-fi", "wifi"), ("battery", "battery.75percent"), ("bluetooth", "wave.3.right"),
                     ("sound", "speaker.wave.2.fill"), ("volume", "speaker.wave.2.fill"), ("focus", "moon.fill"),
                     ("nowplaying", "play.fill"), ("now playing", "play.fill"), ("display", "sun.max.fill"),
                     ("airdrop", "dot.radiowaves.up.forward"), ("screenmirroring", "rectangle.on.rectangle"),
                     ("user", "person.fill"), ("keyboard", "keyboard"), ("clock", "clock.fill")]
        guard let hit = table.first(where: { t.contains($0.0) }) else { return nil }
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium).applying(.init(paletteColors: [.white]))
        return NSImage(systemSymbolName: hit.1, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }

    /// Sorun giderme: `open MacClean.app --args --ikon-raporu` eşleşmeleri dosyaya yazar.
    private static func report(_ slots: [Slot], _ glyphs: [CGWindowID: NSImage], _ all: [Candidate], _ icons: [HiddenIcon]) {
        var text = "gizli: \(slots.map { "\($0.id) \($0.range) simge: \(glyphs[$0.id].map { "\($0.size) şablon=\($0.isTemplate)" } ?? "yok")" })\nekran kaydı izni: \(Glyphs.allowed)\nbulunan: \(icons.map(\.name))\n"
        for c in all {
            var names: CFArray?
            AXUIElementCopyActionNames(c.element, &names)
            text += "\(c.app.bundleIdentifier ?? "?") x=\(c.midX) \(c.texts) \(names as? [String] ?? [])\n"
        }
        try? text.write(toFile: NSHomeDirectory() + "/Library/Logs/MacClean-ikonlar.txt", atomically: true, encoding: .utf8)
    }

    /// İkona tıklanmış gibi davranır. Menü kapanana dek dönmeyebilir, o yüzden arka planda.
    func press() {
        let element = element
        DispatchQueue.global(qos: .userInitiated).async {
            AXUIElementPerformAction(element, kAXPressAction as CFString)
        }
    }

    private static func value(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v : nil
    }
}

/// Büyük uygulama ikonunu bellekte tutmamak için 44 piksele indirir.
func smallIcon(_ icon: NSImage?) -> NSImage {
    let size = NSSize(width: 22, height: 22)
    guard let icon, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 44, pixelsHigh: 44, bitsPerSample: 8,
                                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { return NSImage(size: size) }
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    icon.draw(in: NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    let image = NSImage(size: size)
    image.addRepresentation(rep)
    return image
}
