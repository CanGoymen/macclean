import AppKit

/// En çok RAM, CPU veya GPU kullananlar. Aşağı sürüklenen uygulama kapatılır.
final class UsageView: ListPanel {
    private static let type = NSPasteboard.PasteboardType("tech.curiosity.macclean.process")
    private var items: [Usage] = []
    /// Kapatılması istenenler ve isteğin zamanı.
    private var closing: [String: (usage: Usage, since: Date)] = [:]
    private var message: String?
    private var closed: (count: Int, total: Double) = (0, 0) // birlikte kapatılanların toplamı
    private var loading = false
    private let metric: Metric
    private let heading: String
    private var times = CPUTimes()
    private var smooth: [String: Double] = [:]
    private var ticks = 0
    /// Kullanılmadığı için önerilenler; listenin başında durur.
    private var suggested: Set<String> = []
    private var busy: (pids: Set<pid_t>, at: Date) = ([], .distantPast)

    init(_ metric: Metric, origin: NSPoint, width: CGFloat, menu: @escaping () -> NSMenu) {
        self.metric = metric
        heading = metric == .cpu ? L("En çok işlemci kullananlar", "Top CPU users") : metric == .gpu ? L("En çok ekran kartı kullananlar", "Top GPU users") : L("En çok RAM kullananlar", "Top memory users")
        super.init(origin: origin, width: width, menu: menu,
                   drop: DropZone(L("Kapatmak için buraya sürükle", "Drag here to quit"), type: Self.type), showsPill: false)
        status.stringValue = heading
        drop.onDrop = { [weak self] info in
            self?.quit((info.draggingPasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: Self.type) })
        }
        table.setDraggingSourceOperationMask([], forLocal: false)
        refresh()
        // İlk CPU/GPU ölçümü yalnızca başlangıç noktasıdır; kısa süre sonra ikincisi gelir.
        if metric != .memory {
            spinner.startAnimation(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Panel açıkken saniyede bir çağrılır; sürükleme sırasında liste oynamaz.
    override func tick() {
        ticks += 1
        // CPU sıralaması çabuk değişir; satırlar kaçmasın diye daha seyrek yenilenir.
        if NSEvent.pressedMouseButtons == 0, metric == .memory || ticks % 2 == 0 { refresh() }
    }

    func refresh() {
        guard !loading else { return }
        loading = true
        let metric = metric, keep = Set(closing.keys), first = times.byPid.isEmpty
        var times = times, busy = busy
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let top = Processes.top(by: metric, previous: &times, keep: keep)
            if Date().timeIntervalSince(busy.at) > 5 { busy = (Busy.pids(), Date()) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.times = times
                self.busy = busy
                self.loading = false
                if metric == .memory || !first { self.update(self.steady(top)) }
            }
        }
    }

    /// Anlık sıçramalar listeyi zıplatmasın diye CPU değeri öncekiyle yumuşatılır.
    private func steady(_ top: [Usage]) -> [Usage] {
        guard metric != .memory else { return top }
        let result = top.map { u -> Usage in
            var u = u
            if let old = smooth[u.key] {
                if metric == .cpu { u.cpu = u.cpu * 0.6 + old * 0.4 } else { u.gpu = u.gpu * 0.6 + old * 0.4 }
            }
            return u
        }.sorted { value($0) > value($1) }
        smooth = Dictionary(uniqueKeysWithValues: result.map { ($0.key, value($0)) })
        return result
    }

    private func unused(_ list: [Usage], busy: Set<pid_t>) -> [Usage] {
        let candidates = SmartClean.candidates(), ignored = SmartClean.ignored
        return list.filter {
            closing[$0.key] == nil && SmartClean.isUnused($0, metric: metric, idle: LastUsed.shared.idle($0.key),
                                                          candidates: candidates, busy: busy, ignored: ignored)
        }
    }

    private func suggest(_ top: [Usage]) {
        let found = unused(top, busy: busy.pids)
        suggested = Set(found.map(\.key))
        showsPill = !found.isEmpty
        pill.title = L("Kullanılmayan \(found.count) uygulamayı kapat", "Quit \(found.count) unused app\(found.count == 1 ? "" : "s")")
            + " · \(text(found.reduce(0) { $0 + value($1) }))"
    }

    /// Yalnızca gösterilenler kapatılır; arada kullanılmaya veya iş yapmaya başlayan atlanır.
    override func pillPressed() {
        let shown = items.filter { suggested.contains($0.key) }
        quit(unused(shown, busy: Busy.pids()).map(\.key))
        suggest(items)
    }

    private func value(_ u: Usage) -> Double { u.value(metric) }
    private func text(_ v: Double) -> String { 
        guard metric != .memory else { return bytes(Int64(v)) }
        // GPU payları çoğu zaman %1'in altındadır, küçük değerlerde ondalık gösterilir.
        return percent(v, digits: metric == .gpu && v < 0.1 ? 1 : 0)
    }

    private func update(_ top: [Usage]) {
        spinner.stopAnimation(nil)
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let alive = Set(top.map(\.key))
        for (key, c) in closing where !alive.contains(key) && !c.usage.pids.contains(where: { kill($0, 0) == 0 }) {
            closing[key] = nil
            closed = (closed.count + 1, closed.total + value(c.usage))
            let what = closed.count == 1 ? c.usage.name : L("\(closed.count) uygulama", "\(closed.count) apps")
            let unit = metric == .memory ? "" : metric == .cpu ? " CPU" : " GPU"
            message = L("\(what) kapandı · \(text(closed.total))\(unit) \(metric == .memory ? "açıldı" : "boşaldı")",
                        "\(what) quit · \(text(closed.total))\(unit) freed")
        }
        if let stuck = closing.values.first(where: { Self.canForce($0.since) }) {
            message = L("\(stuck.usage.name) kapanmadı. Yeniden bırakırsan zorla kapanır", "\(stuck.usage.name) is still open. Drop it again to force quit")
        }
        let selected = Set(table.selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0].key : nil })
        suggest(top)
        items = top.filter { suggested.contains($0.key) } + top.filter { !suggested.contains($0.key) }
        table.reloadData()
        table.selectRowIndexes(IndexSet(items.indices.filter { selected.contains(items[$0].key) }), byExtendingSelection: false)
        status.stringValue = message ?? (top.isEmpty && metric == .gpu ? L("Şu an ekran kartını kullanan uygulama yok", "No apps are using the GPU right now") : heading)
        status.toolTip = status.stringValue
    }

    /// Uygulamaya kaydetmeyi sorması için süre tanınır; zorla kapatma ancak ondan sonra.
    private static func canForce(_ since: Date) -> Bool { Date().timeIntervalSince(since) > 5 }

    func quit(_ keys: [String]) {
        if closing.isEmpty { closed = (0, 0) }
        for u in items where keys.contains(u.key) {
            if let c = closing[u.key] {
                guard Self.canForce(c.since) else { continue }
                Processes.quit(u, force: true)
            } else {
                Processes.quit(u, force: false)
            }
            closing[u.key] = (u, Date())
            message = L("\(u.name) kapatılıyor…", "Quitting \(u.name)…")
        }
        status.stringValue = message ?? status.stringValue
        table.deselectAll(nil)
        table.reloadData()
    }

    /// Çift tık uygulamayı öne getirir: kapatmadan önce bakmak için.
    override func open(row: Int) {
        guard items[row].isApp else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: items[row].path))
    }
    override var count: Int { items.count }
    override func fill(_ cell: ItemCell, row: Int) {
        let u = items[row], tip = suggested.contains(u.key)
        let detail = closing[u.key] != nil ? L("kapatılıyor…", "quitting…") : tip ? SmartClean.ago(LastUsed.shared.idle(u.key))
            : u.isApp ? (u.pids.count > 1 ? L("\(u.pids.count) işlem", "\(u.pids.count) processes") : L("uygulama", "app")) : L("komut satırı", "command line") + " · \(u.pids.first ?? 0)"
        cell.show(icon: appIcon(u.path), title: u.name, detail: detail, size: text(value(u)),
                  share: value(u) / max(0.0001, items.map(value).max() ?? 0), highlighted: tip)
        cell.onIgnore = !tip ? nil : { [weak self] in
            SmartClean.ignored.append(u.key)
            self?.refresh()
        }
        cell.alphaValue = closing[u.key] != nil ? 0.45 : 1
        cell.toolTip = u.path
    }
    override func dragItem(row: Int) -> NSPasteboardWriting? {
        let item = NSPasteboardItem()
        item.setString(items[row].key, forType: Self.type)
        return item
    }
}
