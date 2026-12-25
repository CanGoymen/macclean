import AppKit

/// Çentiğin üstünde duran pencere. Kapalıyken çentikle aynı boyda ve görünmez;
/// fare gelince aşağı inip büyür. Kapalıyken zamanlayıcı ve içerik yoktur.
final class NotchController {
    enum Mode { case closed, compact, full }

    private static let width: CGFloat = 380, header: CGFloat = 68, icons: CGFloat = 42
    private static let margin: CGFloat = 16 // yayın taşma payı

    private let makeMenu: () -> NSMenu
    private let window = NotchWindow()
    private let root = NotchView()
    private var mode = Mode.closed
    private var notch = NSRect.zero    // ekran koordinatı
    private var shape = Drop(half: 0, bottom: 0)
    private var content: PanelContent?
    private var timer: Timer?
    private var monitors: [Any] = []
    private var animation = 0          // süren animasyonun kimliği
    private var openedByDrag = false

    init(menu: @escaping () -> NSMenu) {
        makeMenu = menu
        window.contentView = root
        root.controller = self
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.place() }
        place()
        window.orderFrontRegardless()
    }

    // MARK: Yerleşim

    /// Çentikli ekranı bulur. Çentik yoksa ana ekranın üst ortasında aynı boyda bir alan kullanılır.
    private func place() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else { return }
        let f = screen.frame
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            notch = NSRect(x: l.maxX, y: f.maxY - screen.safeAreaInsets.top, width: r.minX - l.maxX, height: screen.safeAreaInsets.top)
        } else {
            let h = max(24, f.maxY - screen.visibleFrame.maxY)
            notch = NSRect(x: f.midX - 80, y: f.maxY - h, width: 160, height: h)
        }
        finishClosing()
    }

    private func target(_ mode: Mode) -> Drop {
        let compact = notch.height + 6 + Self.header + Self.icons
        switch mode {
        case .closed: return Drop(half: notch.width / 2, bottom: notch.height)
        case .compact: return Drop(half: Self.width / 2, bottom: compact)
        case .full: return Drop(half: Self.width / 2, bottom: compact + ListPanel.height)
        }
    }

    /// Panelin o anki hedef alanı, ekran koordinatında.
    private var area: NSRect {
        guard mode != .closed else { return notch }
        let t = target(mode)
        return NSRect(x: notch.midX - t.half, y: notch.maxY - t.bottom, width: t.half * 2, height: t.bottom)
    }

    // MARK: Durum geçişi

    func go(_ next: Mode, list: PanelContent.List = .files, byDrag: Bool = false) {
        guard next != mode else {
            if next == .full { content?.show(list, menu: makeMenu) }
            return
        }
        let previous = mode
        mode = next
        if next == .closed { return close() }
        openedByDrag = byDrag

        if previous == .closed {
            let t = target(.full)
            let size = NSSize(width: Self.width + 2 * Self.margin, height: t.bottom + Self.margin)
            window.setFrame(NSRect(x: notch.midX - size.width / 2, y: notch.maxY - size.height, width: size.width, height: size.height),
                            display: true)
            if content == nil { showContent() }
            shape = target(.closed)
            startWatching()
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        if next == .full {
            content?.show(list, menu: makeMenu)
            if !byDrag { window.makeKey() }
        }
        root.trackingFrame = window.convertFromScreen(area)
        animate(to: target(next), opening: previous != .full, fromNotch: previous == .closed, seconds: next == .full ? 0.68 : 0.62) { [weak self] in
            if self?.mode == .compact { self?.content?.removeList() }
        }
    }

    private func showContent() {
        let c = PanelContent(frame: NSRect(x: Self.margin, y: 0, width: Self.width, height: window.frame.height - notch.height - 6),
                             notchMaxX: notch.maxX, menuBarY: NSScreen.screens[0].frame.maxY - notch.maxY)
        c.closePanel = { [weak self] in self?.go(.closed) }
        c.alphaValue = 0
        root.addSubview(c)
        content = c
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.35
            $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.8, 1)
            c.animator().alphaValue = 1
        }
    }

    private func close() {
        stopWatching()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.14; content?.animator().alphaValue = 0 }
        animate(to: target(.closed), opening: false, fromNotch: false, seconds: 0.28) { [weak self] in
            self?.finishClosing()
        }
    }

    /// Animasyonsuz kapalı hal: içerik bellekten atılır, pencere çentik boyuna iner.
    private func finishClosing() {
        animation += 1
        mode = .closed
        stopWatching()
        content?.removeFromSuperview()
        content = nil
        root.shape.removeAllAnimations()
        window.setFrame(notch, display: true)
        root.trackingFrame = NSRect(origin: .zero, size: notch.size)
        // Köşeler gerçek çentiğin dışına taşmasın.
        let r = NSRect(x: 0, y: 0, width: notch.width, height: notch.height + 12).insetBy(dx: 1, dy: 1)
        set(path: CGPath(roundedRect: r, cornerWidth: 9, cornerHeight: 9, transform: nil))
        DispatchQueue.main.async { malloc_zone_pressure_relief(nil, 0) }
    }

    private func set(path: CGPath) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.shape.path = path
        CATransaction.commit()
    }

    private func animate(to end: Drop, opening: Bool, fromNotch: Bool, seconds: Double, done: @escaping () -> Void) {
        animation += 1
        let id = animation, size = window.frame.size
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let frames = calm ? [end, end] : Drop.frames(from: shape, to: end, opening: opening, fromNotch: fromNotch)
        shape = end
        set(path: end.path(notch: notch.size, in: size))
        // Kareler önceden hesaplanır; animasyonu sistem oynatır, uygulama CPU harcamaz.
        let a = CAKeyframeAnimation(keyPath: "path")
        a.values = frames.map { $0.path(notch: notch.size, in: size) }
        a.duration = calm ? 0.01 : seconds
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in if self?.animation == id { done() } }
        root.shape.add(a, forKey: "drop")
        CATransaction.commit()
    }

    // MARK: Fare

    private func startWatching() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.content?.tick()
            self?.closeIfLeft()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // İlk CPU ölçümü iki örnek arasındaki farktır.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.content?.tick() }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            self?.go(.closed)
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] _ in
            guard let self, self.openedByDrag, !self.area.contains(NSEvent.mouseLocation) else { return }
            self.go(.closed)
        }) { monitors.append(m) }
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    fileprivate func mouseEntered() {
        // Çentiğin yanından hızla geçerken açılmasın.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { [weak self] in
            guard let self, self.mode == .closed, self.mouseInside else { return }
            self.go(.compact)
        }
    }

    fileprivate func mouseExited() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.closeIfLeft() }
    }

    private var mouseInside: Bool { area.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) }

    /// Küçük panel fare çıkınca kapanır; büyük panel dışarı tıklanınca veya Esc ile.
    private func closeIfLeft() {
        if mode == .compact, !mouseInside, NSEvent.pressedMouseButtons == 0 { go(.closed) }
    }

    /// Finder'dan dosya geldi: dosya listesi açılır ve süpürge belirir.
    fileprivate func outsideDrag() {
        if mode == .full { go(.full) } else { go(.full, byDrag: true) }
        content?.armForOutsideDrag()
    }

    fileprivate func clicked(at p: NSPoint) {
        let fromTop = root.bounds.height - p.y
        guard mode != .full || fromTop < notch.height + Self.header else { return }
        let list: PanelContent.List
        if let content {
            guard let hit = content.list(at: p) else { return }
            list = hit
        } else { list = .files }
        if mode != .full { return go(.full, list: list) }
        // Açık listenin düğmesine yeniden basmak küçültür, diğerininki listeyi değiştirir.
        content?.list == list ? go(.compact) : go(.full, list: list)
    }
}

final class NotchWindow: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } // menü çubuğunun üstünde kal
    override func cancelOperation(_ sender: Any?) { (contentView as? NotchView)?.controller?.go(.closed) } // Esc
}

/// Siyah zemin ve çentik biçimli maske.
final class NotchView: NSView {
    weak var controller: NotchController?
    let shape = CAShapeLayer()
    private var area: NSTrackingArea?

    var trackingFrame = NSRect.zero {
        didSet {
            if let area { removeTrackingArea(area) }
            let a = NSTrackingArea(rect: trackingFrame, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
            addTrackingArea(a)
            area = a
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = .black
        layer?.mask = shape
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseEntered(with e: NSEvent) { controller?.mouseEntered() }
    override func mouseExited(with e: NSEvent) { controller?.mouseExited() }
    override func mouseUp(with e: NSEvent) { controller?.clicked(at: convert(e.locationInWindow, from: nil)) }

    /// Çentiğe dosya sürüklenince panel açılır; yalnızca süpürgeye bırakmak dosyayı çöpe taşır.
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
        if s.draggingSource == nil { controller?.outsideDrag() }
        return []
    }
}

/// Panelin içi: disk halkası, CPU/RAM barları, gizli ikonlar ve istenince büyük dosyalar.
final class PanelContent: NSView {
    var closePanel: (() -> Void)?
    // Beş eşit sütun: 60 genişlik, 11 aralık.
    private let disk = Gauge(L("BOŞ ALAN", "FREE"), .disk, frame: NSRect(x: 18, y: 15, width: 60, height: 40))
    private let cpu: Meter
    private let ram = Meter("RAM", .segments, count: 14, frame: NSRect(x: 231, y: 15, width: 60, height: 40))
    private let gpu = Meter("GPU", .segments, count: 14, frame: NSRect(x: 160, y: 15, width: 60, height: 40))
    private let heat = Gauge(L("ISI", "TEMP"), .thermometer, frame: NSRect(x: 302, y: 15, width: 60, height: 40))
    private let row = NSView(frame: NSRect(x: 18, y: 68, width: 344, height: 32))
    private let stats = Stats()
    enum List { case files, memory, cpu, gpu }
    private(set) var list: List?
    private var panel: ListPanel?
    private var ticks = 0
    private let notchMaxX: CGFloat, menuBarY: CGFloat
    override var isFlipped: Bool { true }

    init(frame: NSRect, notchMaxX: CGFloat, menuBarY: CGFloat) {
        self.notchMaxX = notchMaxX
        self.menuBarY = menuBarY
        cpu = Meter("CPU", .perBar, count: stats.cores().count, frame: NSRect(x: 89, y: 15, width: 60, height: 40))
        super.init(frame: frame)
        for v in [disk, cpu, gpu, ram, heat, row] { addSubview(v) }
        refreshDisk()
        showIcons()
        ram.clickable = true
        cpu.clickable = true
        gpu.clickable = true
        heat.isHidden = true
        readHeat()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    func tick() {
        let cores = stats.cores()
        cpu.show(cores, total: cores.isEmpty ? 0 : cores.reduce(0, +) / Double(cores.count))
        gpu.show([], total: stats.gpu())
        ram.show([], total: stats.memory())
        panel?.disarmIfReleased()
        panel?.tick()
        ticks += 1
        if ticks % 2 == 0 {
            refreshDisk()
            readHeat()
        }
    }

    /// Sensörleri okumak onlarca milisaniye sürebilir, o yüzden arka planda.
    private static let heatQueue = DispatchQueue(label: "tech.curiosity.macclean.heat", qos: .utility)
    private static var thermometer: Thermometer?? = nil // yalnızca heatQueue; bir kez aranır
    private func showHeat(_ celsius: Double?) {
        heat.isHidden = celsius == nil
        guard let celsius else { return }
        heat.show("\(Int(celsius.rounded()))°", level: (celsius - 20) / 80) // 20° boş, 100° dolu
        heat.toolTip = L("Çipin en sıcak noktası", "Hottest point of the chip")
    }

    private func readHeat() {
        Self.heatQueue.async { [weak self] in
            if Self.thermometer == nil { Self.thermometer = .some(Thermometer()) }
            let value = Self.thermometer??.read()
            DispatchQueue.main.async { self?.showHeat(value) }
        }
    }

    func refreshDisk() {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey,
                                         .volumeAvailableCapacityKey, .volumeTotalCapacityKey]
        // Önbelleğe alınmış değer gelmesin diye her seferinde yeni URL.
        guard let v = try? URL(fileURLWithPath: home).resourceValues(forKeys: keys),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity, total > 0
        else { return }
        let now = Int64(v.volumeAvailableCapacity ?? 0)
        disk.show(short(free), level: 1 - Double(free) / Double(total))
        // Silinen dosyaları yerel Time Machine anlık görüntüsü bir süre daha tutabilir.
        disk.toolTip = L("Toplam \(bytes(Int64(total))), şu an fiilen boş \(bytes(now)). Aradaki farkı macOS yer gerektikçe açar.",
                         "\(bytes(Int64(total))) total, \(bytes(now)) free right now. macOS frees the rest when it is needed.")
    }

    private func short(_ n: Int64) -> String {
        n >= 10_000_000_000 ? "\(Int((Double(n) / 1e9).rounded())) GB" : bytes(n)
    }

    // MARK: Gizli ikonlar

    private func showIcons() {
        guard HiddenIcon.allowed else {
            let n = HiddenIcon.count(notchMaxX: notchMaxX, menuBarY: menuBarY)
            guard n > 0 else { return note(L("Çentiğin arkasında gizli ikon yok", "No icons hidden behind the notch")) }
            let b = Pill(L("Çentikte kalan \(n) ikonu göster", "Show \(n) icon\(n == 1 ? "" : "s") hidden by the notch"), tint: NSColor(white: 1, alpha: 0.16),
                         frame: NSRect(x: 0, y: 2, width: row.frame.width, height: 26))
            b.toolTip = L("Erişilebilirlik izni gerekir", "Needs Accessibility permission")
            b.target = self
            b.action = #selector(askPermission)
            row.addSubview(b)
            return
        }
        let x = notchMaxX, y = menuBarY
        HiddenIcon.queue.async { [weak self] in
            let found = HiddenIcon.find(notchMaxX: x, menuBarY: y)
            DispatchQueue.main.async {
                self?.fill(found)
                guard !found.isEmpty, Glyphs.shouldAsk else { return }
                // İkonlar bir an görülsün, sonra izin penceresi panelin arkasında kalmasın.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    self?.closePanel?()
                    Glyphs.askOnce()
                }
            }
        }
    }

    private func note(_ text: String) {
        let l = label(11, .regular, Palette.dim)
        l.stringValue = text
        l.alignment = .center
        l.frame = NSRect(x: 0, y: 8, width: row.frame.width, height: 16)
        row.addSubview(l)
    }

    func fill(_ icons: [HiddenIcon]) {
        guard !icons.isEmpty else { return note(L("Çentiğin arkasında gizli ikon yok", "No icons hidden behind the notch")) }
        let doc = IconRow(icons, minWidth: row.frame.width)
        doc.onPress = { [weak self] icon in
            self?.closePanel?() // açılan menünün üstünü örtmesin
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { icon.press() }
        }
        let scroll = SideScroll(frame: row.bounds)
        scroll.drawsBackground = false
        scroll.documentView = doc
        row.addSubview(scroll)
    }

    @objc private func askPermission() {
        closePanel?()
        HiddenIcon.askPermission()
    }

    // MARK: Büyük dosyalar ve RAM

    /// Tıklanan yerin açtığı liste: CPU, GPU, RAM ya da (geri kalan her yer) büyük dosyalar. Sıcaklık bir şey açmaz.
    func list(at windowPoint: NSPoint) -> List? {
        let p = convert(windowPoint, from: nil)
        func over(_ m: NSView) -> Bool { m.frame.insetBy(dx: -4, dy: -10).contains(p) }
        if over(heat) { return nil }
        return over(ram) ? .memory : over(gpu) ? .gpu : over(cpu) ? .cpu : .files
    }

    func show(_ next: List, menu: @escaping () -> NSMenu) {
        guard list != next else { return }
        let old = panel, origin = NSPoint(x: 18, y: 110)
        switch next {
        case .files:
            let f = FilesView(origin: origin, width: 344, menu: menu)
            f.onDiskChange = { [weak self] in self?.refreshDisk() }
            panel = f
        case .memory:
            panel = UsageView(.memory, origin: origin, width: 344, menu: menu)
        case .cpu:
            panel = UsageView(.cpu, origin: origin, width: 344, menu: menu)
        case .gpu:
            panel = UsageView(.gpu, origin: origin, width: 344, menu: menu)
        }
        list = next
        guard let panel else { return }
        addSubview(panel)
        guard let old else { return }
        panel.alphaValue = 0
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.2
            old.animator().alphaValue = 0
            panel.animator().alphaValue = 1
        } completionHandler: { old.removeFromSuperview() }
    }

    func armForOutsideDrag() { panel?.armForOutsideDrag() }

    func removeList() {
        panel?.removeFromSuperview()
        panel = nil
        list = nil
    }
}
