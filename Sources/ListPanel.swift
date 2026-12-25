import AppKit
import UniformTypeIdentifiers

/// İki listenin (büyük dosyalar, RAM) ortak düzeni: düğme, liste ve bırakma alanı.
class ListPanel: NSView, NSTableViewDataSource, NSTableViewDelegate {
    static let height: CGFloat = 392
    let pill: Pill
    let status = label(11, .medium, Palette.dim)
    let spinner = NSProgressIndicator()
    let table = NSTableView()
    let drop: DropZone
    private let makeMenu: () -> NSMenu
    private let scroll = NSScrollView(), more: NSButton
    /// Düğme yoksa liste yukarı kayar.
    var showsPill: Bool { didSet { if showsPill != oldValue { place() } } }
    override var isFlipped: Bool { true }

    init(origin: NSPoint, width: CGFloat, menu: @escaping () -> NSMenu, drop: DropZone, showsPill: Bool = true) {
        makeMenu = menu
        self.showsPill = showsPill
        more = NSButton(image: NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: L("Menü", "Menu"))!, target: nil, action: nil)
        self.drop = drop
        pill = Pill("", tint: Palette.green, frame: NSRect(x: 0, y: 6, width: width, height: 36))
        super.init(frame: NSRect(origin: origin, size: NSSize(width: width, height: Self.height)))
        pill.target = self
        pill.action = #selector(press)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        more.target = self
        more.action = #selector(showMenu)
        more.isBordered = false
        more.contentTintColor = Palette.dim

        let column = NSTableColumn()
        column.width = width
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.headerView = nil
        table.rowHeight = 40
        table.intercellSpacing = NSSize(width: 0, height: 4)
        table.style = .plain
        table.backgroundColor = .clear
        table.allowsMultipleSelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openRow)
        table.setDraggingSourceOperationMask([.move, .generic], forLocal: true)
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        for v in [pill, status, spinner, more, scroll, drop] as [NSView] { addSubview(v) }
        place()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func place() {
        let top: CGFloat = showsPill ? 53 : 7, width = frame.width
        pill.isHidden = !showsPill
        status.frame = NSRect(x: 6, y: top, width: width - 64, height: 16)
        spinner.frame = NSRect(x: width - 46, y: top, width: 16, height: 16)
        more.frame = NSRect(x: width - 24, y: top - 2, width: 20, height: 20)
        scroll.frame = NSRect(x: 0, y: top + 23, width: width, height: 355 - top)
    }

    // Alt sınıfların doldurduğu yerler
    var count: Int { 0 }
    func fill(_ cell: ItemCell, row: Int) {}
    func dragItem(row: Int) -> NSPasteboardWriting? { nil }
    func dragEnded(_ s: NSDraggingSession, _ operation: NSDragOperation) {}
    func open(row: Int) {}
    func pillPressed() {}
    func tick() {}

    /// Finder'dan sürüklenirken de süpürge görünsün; bırakılınca saniyelik yoklama gizler.
    func armForOutsideDrag() { drop.armed = true }
    func disarmIfReleased() { if drop.armed, NSEvent.pressedMouseButtons == 0 { drop.armed = false } }

    @objc private func press() { pillPressed() }
    @objc private func openRow() { if table.clickedRow >= 0 { open(row: table.clickedRow) } }
    @objc private func showMenu(_ sender: NSButton) {
        makeMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { count }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = t.makeView(withIdentifier: id, owner: nil) as? ItemCell ?? ItemCell(id)
        fill(cell, row: row)
        return cell
    }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { CardRow() }
    func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? { dragItem(row: row) }
    func tableView(_ t: NSTableView, draggingSession s: NSDraggingSession, willBeginAt p: NSPoint, forRowIndexes rows: IndexSet) {
        drop.start = p
        drop.armed = true
    }
    func tableView(_ t: NSTableView, draggingSession s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
        drop.armed = false
        drop.start = nil
        dragEnded(s, operation)
    }

    // Küçük ikonlar türe veya uygulamaya göre bir kez çizilir; panel kapanınca bırakılır.
    private var icons: [String: NSImage] = [:]
    func appIcon(_ path: String) -> NSImage { cached(path) { NSWorkspace.shared.icon(forFile: path) } }
    func fileIcon(_ ext: String) -> NSImage {
        cached("." + ext) { NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data) }
    }
    private func cached(_ key: String, _ make: () -> NSImage) -> NSImage {
        if let i = icons[key] { return i }
        let i = smallIcon(make())
        icons[key] = i
        return i
    }
}

/// Yuvarlak köşeli satır: seçilince aydınlanır.
final class CardRow: NSTableRowView {
    override func drawSelection(in dirty: NSRect) {
        NSColor(white: 1, alpha: 0.14).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 2), xRadius: 11, yRadius: 11).fill()
    }
    override var isEmphasized: Bool { get { false } set {} }
}

/// İkon, ad, boyut ve arkada büyüklüğü gösteren hafif dolgu.
final class ItemCell: NSTableCellView {
    private let icon = NSImageView(frame: NSRect(x: 10, y: 9, width: 22, height: 22))
    private let title = label(12.5, .medium), detail = label(10, .regular, Palette.dim)
    private let size = label(12, .semibold)
    private var share = 0.0
    private let ignore = NSButton(image: NSImage(systemSymbolName: "eye.slash", accessibilityDescription: L("Bunu önerme", "Don't suggest this"))!, target: nil, action: nil)
    /// Yalnızca önerilen satırlarda: bir daha önerilmesin.
    var onIgnore: (() -> Void)? { didSet { ignore.isHidden = onIgnore == nil; needsLayout = true } }
    override var isFlipped: Bool { true }

    init(_ id: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        identifier = id
        title.lineBreakMode = .byTruncatingMiddle
        detail.lineBreakMode = .byTruncatingMiddle
        size.alignment = .right
        ignore.isBordered = false
        ignore.contentTintColor = Palette.dim
        ignore.toolTip = L("Bunu önerme", "Don't suggest this")
        ignore.target = self
        ignore.action = #selector(ignorePressed)
        ignore.isHidden = true
        for v in [icon, title, detail, size, ignore] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func ignorePressed() { onIgnore?() }

    override func layout() {
        super.layout()
        ignore.frame = NSRect(x: bounds.width - 30, y: 10, width: 20, height: 20)
        let w = bounds.width - (onIgnore == nil ? 0 : 24)
        title.frame = NSRect(x: 42, y: 5, width: w - 42 - 90, height: 17)
        detail.frame = NSRect(x: 42, y: 22, width: w - 42 - 90, height: 14)
        size.frame = NSRect(x: w - 88, y: 12, width: 76, height: 17)
    }

    func show(icon image: NSImage, title t: String, detail d: String, size s: String, share p: Double, highlighted: Bool = false) {
        detail.textColor = highlighted ? Palette.green : Palette.dim
        icon.image = image
        title.stringValue = t
        detail.stringValue = d
        size.stringValue = s
        share = max(0, min(1, p))
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        let card = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
        NSColor(white: 1, alpha: 0.045).setFill()
        card.fill()
        NSGraphicsContext.saveGraphicsState()
        card.addClip()
        NSGradient(starting: Palette.green.withAlphaComponent(0.05), ending: Palette.green.withAlphaComponent(0.24))?
            .draw(in: NSRect(x: 0, y: 0, width: bounds.width * share, height: bounds.height), angle: 0)
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// Bırakma alanı: boştayken görünmez. Sürükleme başlayınca listenin altından yükselir, üstüne
/// gelince parlar, süpürge büyüyüp süpürür gibi sallanır.
final class DropZone: NSView {
    var onDrop: ((NSDraggingInfo) -> Void)?
    var armed = false { didSet { if armed != oldValue { restyle(); reveal(armed) } } }
    private static let shown = NSRect(x: 0, y: 318, width: 344, height: 60)
    private var hot = false { didSet { if hot != oldValue { restyle(); sweep(hot) } } }
    private let badge = CALayer(), shape = CALayer(), glow = CAGradientLayer()
    private let image = broomImage()

    init(_ hint: String, type: NSPasteboard.PasteboardType) {
        super.init(frame: Self.shown.offsetBy(dx: 0, dy: 26))
        isHidden = true
        alphaValue = 0
        wantsLayer = true
        layer?.cornerRadius = 18
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        glow.type = .radial
        glow.colors = [Palette.red.withAlphaComponent(0.8).cgColor, Palette.red.withAlphaComponent(0).cgColor]
        glow.bounds = CGRect(x: 0, y: 0, width: 260, height: 180)
        glow.position = center
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        badge.bounds = CGRect(x: 0, y: 0, width: 38, height: 38)
        badge.position = center
        badge.cornerRadius = 19
        shape.bounds = CGRect(origin: .zero, size: image.size)
        shape.position = center
        shape.contentsScale = 2
        shape.contents = tinted(.white)
        for l in [glow, badge, shape] { layer?.addSublayer(l) }
        registerForDraggedTypes([type])
        toolTip = hint
        setAccessibilityElement(true)
        setAccessibilityLabel(hint)
        restyle()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func reveal(_ on: Bool) {
        if on { isHidden = false }
        NSAnimationContext.runAnimationGroup {
            $0.duration = on ? 0.28 : 0.2
            $0.timingFunction = on ? CAMediaTimingFunction(controlPoints: 0.2, 1.3, 0.4, 1) : CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = on ? 1 : 0
            animator().setFrameOrigin(on ? Self.shown.origin : Self.shown.offsetBy(dx: 0, dy: 26).origin)
        } completionHandler: { [weak self] in
            if self?.armed == false { self?.isHidden = true }
        }
    }

    /// Altındaki satırlar görünmesin diye zemin opaktır.
    private func deep(_ red: CGFloat) -> NSColor { NSColor.black.usingColorSpace(.sRGB)!.blended(withFraction: red, of: Palette.red) ?? .black }

    private func restyle() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.22)
        layer?.backgroundColor = deep(hot ? 0.24 : 0.13).cgColor
        layer?.borderColor = Palette.red.withAlphaComponent(hot ? 0.95 : 0.5).cgColor
        glow.opacity = hot ? 1 : 0
        badge.backgroundColor = Palette.red.withAlphaComponent(hot ? 1 : 0).cgColor
        badge.transform = CATransform3DMakeScale(hot ? 1.15 : 0.7, hot ? 1.15 : 0.7, 1)
        shape.opacity = hot ? 1 : 0.7
        CATransaction.commit()
    }

    private func tinted(_ color: NSColor) -> Any? {
        let copy = NSImage(size: image.size, flipped: false) { [image] r in
            image.draw(in: r)
            color.set()
            r.fill(using: .sourceIn)
            return true
        }
        return copy.layerContents(forContentsScale: 2)
    }

    private func sweep(_ on: Bool) {
        shape.removeAnimation(forKey: "sweep")
        guard on, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = -0.22
        a.toValue = 0.22
        a.duration = 0.22
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        shape.add(a, forKey: "sweep")
    }

    /// Sürüklemenin başladığı yer (ekran). Alttaki bir satır tutulunca süpürge imlecin altında
    /// belirir; imleç biraz uzaklaşmadan bırakmak sayılmaz ki kazayla bir şey kapanmasın.
    var start: NSPoint?
    static func farEnough(_ p: NSPoint, from start: NSPoint?) -> Bool {
        guard let start else { return true }
        return hypot(p.x - start.x, p.y - start.y) > 36
    }

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { draggingUpdated(s) }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation {
        guard Self.farEnough(NSEvent.mouseLocation, from: start) else { return [] }
        if !hot {
            hot = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        return s.draggingSourceOperationMask.contains(.move) ? .move : .generic
    }
    override func draggingExited(_ s: NSDraggingInfo?) { hot = false }
    override func draggingEnded(_ s: NSDraggingInfo) { hot = false }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        guard hot else { return false }
        onDrop?(s)
        return true
    }
}

/// SF Symbols'ta süpürge yok; 26 noktalık, eğik duran sade bir süpürge.
func broomImage() -> NSImage {
    NSImage(size: NSSize(width: 26, height: 26), flipped: false) { _ in
        let t = NSAffineTransform()
        t.translateX(by: 13, yBy: 13)
        t.rotate(byDegrees: -38)
        t.translateX(by: -12, yBy: -12.5)
        t.concat()
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 11, y: 11.5, width: 2, height: 13.5), xRadius: 1, yRadius: 1).fill()
        NSBezierPath(roundedRect: NSRect(x: 8.2, y: 9.2, width: 7.6, height: 2.6), xRadius: 1.2, yRadius: 1.2).fill()
        // Kıllar: aşağı doğru açılan, aralıklı dört tutam.
        for i in 0..<4 {
            let a = CGFloat(i), b = NSBezierPath()
            b.move(to: NSPoint(x: 8.2 + a * 1.95, y: 8.3))
            b.line(to: NSPoint(x: 8.2 + a * 1.95 + 1.6, y: 8.3))
            b.line(to: NSPoint(x: 5.2 + a * 3.5 + 2.9, y: 0.8))
            b.line(to: NSPoint(x: 5.2 + a * 3.5, y: 0.8))
            b.close()
            b.lineJoinStyle = .round
            b.fill()
        }
        return true
    }
}
