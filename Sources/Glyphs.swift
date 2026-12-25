import AppKit
import ScreenCaptureKit

/// Menü çubuğundaki gerçek simgeler. Yalnızca gizli ikonların küçük pencereleri yakalanır,
/// ekranın geri kalanı değil. Ekran Kaydı izni yoksa uygulama ikonları kullanılır.
enum Glyphs {
    private static var cache: [CGWindowID: (image: NSImage, date: Date)] = [:] // yalnızca HiddenIcon.queue

    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    private static let askedKey = "ekranKaydiSoruldu"
    /// İzin yoksa ve daha önce sorulmadıysa `true`: kullanıcı reddederse bir daha rahatsız edilmez.
    static var shouldAsk: Bool { !allowed && !UserDefaults.standard.bool(forKey: askedKey) }
    /// Sistem penceresini açar ve uygulamayı Ekran Kaydı listesine ekler.
    static func askOnce() {
        guard shouldAsk else { return }
        UserDefaults.standard.set(true, forKey: askedKey)
        CGRequestScreenCaptureAccess()
    }

    static func capture(_ ids: [CGWindowID]) -> [CGWindowID: NSImage] {
        guard allowed, #available(macOS 14.0, *) else { return [:] }
        cache = cache.filter { ids.contains($0.key) && Date().timeIntervalSince($0.value.date) < 60 }
        let missing = ids.filter { cache[$0] == nil }
        if !missing.isEmpty {
            for (id, shot) in shots(missing) {
                if let image = glyph(from: shot) { cache[id] = (image, Date()) }
            }
        }
        return cache.mapValues(\.image)
    }

    @available(macOS 14.0, *)
    private static func shots(_ ids: [CGWindowID]) -> [CGWindowID: CGImage] {
        let listed = DispatchSemaphore(value: 0)
        var windows: [SCWindow] = []
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { content, _ in
            windows = content?.windows.filter { ids.contains($0.windowID) } ?? []
            listed.signal()
        }
        guard listed.wait(timeout: .now() + 2) == .success else { return [:] }

        let lock = NSLock(), group = DispatchGroup()
        var result: [CGWindowID: CGImage] = [:]
        for w in windows {
            let config = SCStreamConfiguration()
            config.width = Int(w.frame.width * 2)
            config.height = Int(w.frame.height * 2)
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            config.backgroundColor = .clear
            group.enter()
            SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w),
                                             configuration: config) { image, _ in
                lock.lock()
                result[w.windowID] = image
                lock.unlock()
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + 2)
        lock.lock()
        defer { lock.unlock() }
        return result
    }

    /// Saydam kenarları kırpar. Tek renkli simgeler şablona çevrilir ki siyah panelde hep
    /// beyaz görünsün; renkli olanlar olduğu gibi kalır. Boş görüntüde nil döner.
    static func glyph(from shot: CGImage) -> NSImage? {
        let w = shot.width, h = shot.height
        guard w > 0, h > 0,
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(shot, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let raw = c.data else { return nil }
        let px = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var minX = w, maxX = -1, minY = h, maxY = -1, solid = 0, colored = 0
        for y in 0..<h {
            for x in 0..<w {
                let p = px + (y * w + x) * 4
                guard p[3] > 25 else { continue }
                solid += 1
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                if Int(max(p[0], p[1], p[2])) - Int(min(p[0], p[1], p[2])) > Int(p[3]) / 6 { colored += 1 }
            }
        }
        // Tamamen boş ya da zemini de içeren dolu bir kare simge olarak işe yaramaz.
        guard solid > 12, solid < w * h * 9 / 10,
              let cut = c.makeImage()?.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return nil }
        let image = NSImage(cgImage: cut, size: NSSize(width: CGFloat(cut.width) / 2, height: CGFloat(cut.height) / 2))
        image.isTemplate = colored * 20 < solid
        return image
    }
}
