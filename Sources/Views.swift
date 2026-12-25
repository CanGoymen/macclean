import AppKit

enum Palette {
    static let green = NSColor(srgbRed: 0.20, green: 0.84, blue: 0.46, alpha: 1)
    static let amber = NSColor(srgbRed: 1.00, green: 0.72, blue: 0.22, alpha: 1)
    static let red = NSColor(srgbRed: 1.00, green: 0.30, blue: 0.28, alpha: 1)
    static let track = NSColor(white: 1, alpha: 0.13)
    static let dim = NSColor(white: 1, alpha: 0.55)

    /// Kademesiz geçiş: %60'a kadar yeşil, %80 turuncu, %92 ve üstü kırmızı.
    static func heat(_ v: Double) -> NSColor {
        if v < 0.8 { return green.blended(withFraction: max(0, (v - 0.6) / 0.2), of: amber) ?? green }
        return amber.blended(withFraction: min(1, (v - 0.8) / 0.12), of: red) ?? red
    }
    static func cpu(_ v: Double) -> NSColor { v > 0.9 ? red : v > 0.7 ? amber : green }
    /// macOS boş belleği önbellek için kullanır; %80 civarı olağandır.
    static func ram(_ v: Double) -> NSColor { v > 0.95 ? red : v > 0.88 ? amber : green }
}

func label(_ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor = .white) -> NSTextField {
    let l = NSTextField(labelWithString: "")
    l.font = .monospacedDigitSystemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.lineBreakMode = .byTruncatingTail
    return l
}

/// Küçük yeşil barlar. CPU'da her bar bir çekirdek, RAM'de her bar belleğin eşit bir dilimi.
final class Meter: NSView {
    enum Style { case perBar, segments }
    /// Başlık ve bar ölçüleri; disk yazısı da aynılarını kullanır ki hepsi tek hizada dursun.
    static let titleY: CGFloat = 13, barHeight: CGFloat = 22
    static let titleFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    private let title: String, style: Style
    private var bars: [Double], total = 0.0
    var clickable = false { didSet { window?.invalidateCursorRects(for: self) } }
    override func resetCursorRects() { if clickable { addCursorRect(bounds, cursor: .pointingHand) } }

    init(_ title: String, _ style: Style, count: Int, frame: NSRect) {
        self.title = title
        self.style = style
        bars = Array(repeating: 0, count: count)
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ values: [Double], total: Double) {
        if style == .perBar { bars = values }
        self.total = total
        toolTip = "\(title) \(percent(total))" + (clickable ? L("\nEn çok kullananları görmek için tıkla", "\nClick to see the top users") : "")
        needsDisplay = true
    }

    override func draw(_ dirty: NSRect) {
        let font = Self.titleFont
        let name = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: Palette.dim])
        let value = NSAttributedString(string: percent(total),
                                       attributes: [.font: font, .foregroundColor: NSColor.white])
        name.draw(at: NSPoint(x: 0, y: bounds.height - Self.titleY))
        value.draw(at: NSPoint(x: bounds.width - value.size().width, y: bounds.height - Self.titleY))

        guard !bars.isEmpty else { return }
        let gap: CGFloat = 1.5, h = Self.barHeight
        let w = (bounds.width - gap * CGFloat(bars.count - 1)) / CGFloat(bars.count)
        for (i, v) in bars.enumerated() {
            let slot = NSRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: h)
            let radius = min(w / 2, 2)
            Palette.track.setFill()
            NSBezierPath(roundedRect: slot, xRadius: radius, yRadius: radius).fill()
            let lit: Double
            switch style {
            case .perBar: lit = max(0.08, min(1, v))
            case .segments: lit = Double(i) + 0.5 < total * Double(bars.count) ? 1 : 0
            }
            guard lit > 0 else { continue }
            (style == .perBar ? Palette.cpu(v) : title == "RAM" ? Palette.ram(total) : Palette.cpu(total)).setFill()
            var r = slot
            r.size.height = h * CGFloat(lit)
            NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
        }
    }
}

/// Başlığı ve boyu barlarla aynı olan, içi dolan simge; değer simgenin üstünde yazar.
/// Disk pil gibi, sıcaklık yatık bir termometre gibi dolar. Doldukça yeşilden kırmızıya döner.
final class Gauge: NSView {
    enum Shape { case disk, thermometer }
    private let title: String, shape: Shape
    private var text = "", level = 0.0
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)

    init(_ title: String, _ shape: Shape, frame: NSRect) {
        self.title = title
        self.shape = shape
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// `level`: dolu kısım, 0...1.
    func show(_ text: String, level: Double) {
        self.text = text
        self.level = max(0, min(1, level))
        needsDisplay = true
        setAccessibilityLabel("\(title) \(text)")
    }

    override func resetCursorRects() { if shape == .disk { addCursorRect(bounds, cursor: .pointingHand) } }

    override func draw(_ dirty: NSRect) {
        NSAttributedString(string: title, attributes: [.font: Meter.titleFont, .foregroundColor: Palette.dim])
            .draw(at: NSPoint(x: 0, y: bounds.height - Meter.titleY))

        let box = NSRect(x: 0.75, y: 0.75, width: bounds.width - 1.5, height: Meter.barHeight - 1.5)
        let outline: NSBezierPath, inner: NSBezierPath
        var words = box // yazının ortalandığı alan
        switch shape {
        case .disk:
            outline = NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6)
            inner = NSBezierPath(roundedRect: box.insetBy(dx: 2, dy: 2), xRadius: 4, yRadius: 4)
        case .thermometer:
            outline = Self.thermometer(box)
            inner = Self.thermometer(box.insetBy(dx: 2, dy: 2))
            words.origin.x += 9
            words.size.width -= 9
        }
        let color = Palette.heat(level)
        NSGraphicsContext.saveGraphicsState()
        inner.addClip()
        Palette.track.setFill()
        box.fill()
        color.withAlphaComponent(0.62).setFill()
        NSRect(x: 0, y: 0, width: 2 + (bounds.width - 4) * level, height: Meter.barHeight).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor(white: 1, alpha: 0.32).setStroke()
        outline.lineWidth = 1
        outline.stroke()

        let label = NSAttributedString(string: text, attributes: [.font: Self.font, .foregroundColor: NSColor.white, .kern: -0.3])
        let size = label.size()
        label.draw(at: NSPoint(x: words.midX - size.width / 2, y: box.midY - Self.font.capHeight / 2 + Self.font.descender))
    }

    /// Solda hazne, sağa uzanan yuvarlak uçlu boru; tek parça kontur.
    private static func thermometer(_ r: NSRect) -> NSBezierPath {
        let bulb = r.height / 2, tube = r.height * 0.37, c = NSPoint(x: r.minX + bulb, y: r.midY)
        let angle = asin(tube / bulb) * 180 / .pi
        let p = NSBezierPath()
        p.appendArc(withCenter: c, radius: bulb, startAngle: angle, endAngle: 360 - angle)
        p.appendArc(withCenter: NSPoint(x: r.maxX - tube, y: r.midY), radius: tube, startAngle: -90, endAngle: 90)
        p.close()
        return p
    }
}

/// Siyah zemine uygun sade düğme. Sistem düğmesinin cam efekti gereksiz grafik belleği ister.
final class Pill: NSControl {
    var title: String { didSet { needsDisplay = true; setAccessibilityLabel(title) } }
    private let tint: NSColor
    private var pressed = false { didSet { needsDisplay = true } }
    override var isEnabled: Bool { didSet { needsDisplay = true; window?.invalidateCursorRects(for: self) } }

    init(_ title: String, tint: NSColor, frame: NSRect) {
        self.title = title
        self.tint = tint
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirty: NSRect) {
        let on = isEnabled
        (on ? tint.withAlphaComponent(tint.alphaComponent * (pressed ? 0.7 : 1)) : Palette.track).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        let filled = tint.alphaComponent == 1
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: bounds.height > 30 ? 13 : 11, weight: .semibold),
            .foregroundColor: on ? (filled ? NSColor.black : NSColor.white) : Palette.dim])
        let s = text.size()
        text.draw(at: NSPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2))
    }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    override func mouseDown(with e: NSEvent) { if isEnabled { pressed = true } }
    override func mouseUp(with e: NSEvent) {
        guard pressed else { return }
        pressed = false
        if bounds.contains(convert(e.locationInWindow, from: nil)) { sendAction(action, to: target) }
    }
    override func accessibilityPerformPress() -> Bool { isEnabled && sendAction(action, to: target) }
}

final class IconButton: NSButton {
    let entry: HiddenIcon
    init(_ icon: HiddenIcon, frame: NSRect) {
        entry = icon
        super.init(frame: frame)
        image = icon.image
        contentTintColor = .white // yalnızca şablon simgeleri etkiler
        isBordered = false
        imagePosition = .imageOnly
        toolTip = icon.name + L("\n⌘ ile sürükleyerek sırala", "\n⌘-drag to reorder")
        setAccessibilityLabel(icon.name)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) { (superview as? IconRow)?.drag(self, from: e) } else { super.mouseDown(with: e) }
    }
}

/// Gizli ikonların sırası. Menü çubuğundaki gibi tıklanır ve ⌘ ile yer değiştirir.
/// Sıra yalnızca bu panelde geçerlidir; gerçek menü çubuğuna dokunulmaz.
final class IconRow: NSView {
    static let orderKey = "ikonSirasi"
    var onPress: ((HiddenIcon) -> Void)?
    private(set) var buttons: [IconButton] = []

    init(_ icons: [HiddenIcon], minWidth: CGFloat) {
        let names = icons.map(\.name)
        let order = arranged(names, by: UserDefaults.standard.stringArray(forKey: Self.orderKey) ?? [])
        // Bazı simgeler yazı da içerir, o yüzden genişlikleri farklıdır.
        buttons = order.map { icons[$0] }.map {
            IconButton($0, frame: NSRect(x: 0, y: 1, width: max(34, $0.image.size.width + 14), height: 30))
        }
        let total = buttons.reduce(0) { $0 + $1.frame.width }
        super.init(frame: NSRect(x: 0, y: 0, width: max(total, minWidth), height: 32))
        for b in buttons {
            b.target = self
            b.action = #selector(pressed)
            addSubview(b)
        }
        layoutButtons(except: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func pressed(_ b: IconButton) { onPress?(b.entry) }

    private func layoutButtons(except held: IconButton?) {
        var x = max(0, (frame.width - buttons.reduce(0) { $0 + $1.frame.width }) / 2)
        for b in buttons {
            if b !== held { (held == nil ? b : b.animator()).setFrameOrigin(NSPoint(x: x, y: 1)) }
            x += b.frame.width
        }
    }

    fileprivate func drag(_ b: IconButton, from start: NSEvent) {
        let grab = convert(start.locationInWindow, from: nil).x - b.frame.minX
        b.removeFromSuperview() // en üste al
        addSubview(b)
        b.alphaValue = 0.7
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), e.type != .leftMouseUp {
            let x = convert(e.locationInWindow, from: nil).x - grab
            b.setFrameOrigin(NSPoint(x: max(0, min(x, frame.width - b.frame.width)), y: 1))
            let others = buttons.filter { $0 !== b }
            // Yeri, sırayla dizilmiş diğerlerinin ortalarına göre bulunur.
            var edge = max(0, (frame.width - buttons.reduce(0) { $0 + $1.frame.width }) / 2), index = 0
            for o in others where edge + o.frame.width / 2 < b.frame.minX { edge += o.frame.width; index += 1 }
            if buttons.firstIndex(of: b) != index {
                buttons = others
                buttons.insert(b, at: index)
                layoutButtons(except: b)
            }
        }
        b.alphaValue = 1
        layoutButtons(except: nil)
        // Şu an gizli olmayan ikonların eski yeri de unutulmasın.
        let now = buttons.map(\.entry.name)
        let old = UserDefaults.standard.stringArray(forKey: Self.orderKey) ?? []
        UserDefaults.standard.set(now + old.filter { !now.contains($0) }, forKey: Self.orderKey)
    }
}

/// Fare tekerleğini de yatay kaydırmaya çevirir.
final class SideScroll: NSScrollView {
    override func scrollWheel(with e: NSEvent) {
        guard let doc = documentView else { return }
        let d = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
        let x = contentView.bounds.minX - d * (e.hasPreciseScrollingDeltas ? 1 : 12)
        contentView.scroll(to: NSPoint(x: max(0, min(x, doc.frame.width - contentView.bounds.width)), y: 0))
    }
}
