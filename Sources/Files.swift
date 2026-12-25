import AppKit

func droppedURLs(_ info: NSDraggingInfo) -> [URL] {
    let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                   options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    return urls.map { ($0 as NSURL).filePathURL ?? $0 }
}

/// Geri alınabilir: dosyalar Finder çöpüne gider, kalıcı silinmez.
func moveToTrash(_ urls: [URL], done: @escaping ([URL], Error?) -> Void) {
    let allowed = urls.filter { !isProtected($0, home: home) }
    guard !allowed.isEmpty else {
        return done([], NSError(domain: "MacClean", code: 1, userInfo: [
            NSLocalizedDescriptionKey: L("Bu öğe korunuyor, çöpe taşınmadı.", "This item is protected and was not moved."),
            NSLocalizedRecoverySuggestionErrorKey: L("Sistem klasörleri ve Belgeler, İndirilenler gibi ana klasörler taşınmaz.", "System folders and main folders such as Documents and Downloads stay where they are.")]))
    }
    NSWorkspace.shared.recycle(allowed) { moved, error in
        DispatchQueue.main.async { done(Array(moved.keys), error) }
    }
}

/// Temizle düğmesi ve en büyük dosyalar.
final class FilesView: ListPanel {
    // Panel kapanınca yalnızca bu küçük liste kalır.
    private static var files: [BigFile] = []
    private static var scannedAt = Date.distantPast
    private static var scanning = false

    var onDiskChange: (() -> Void)?

    init(origin: NSPoint, width: CGFloat, menu: @escaping () -> NSMenu) {
        super.init(origin: origin, width: width, menu: menu,
                   drop: DropZone(L("Çöpe atmak için buraya sürükle", "Drag here to move to Trash"), type: .fileURL))
        pill.title = L("Hesaplanıyor…", "Calculating…")
        pill.isEnabled = false
        pill.toolTip = L("Uygulama önbellekleri ve Xcode DerivedData. Açık uygulamalara dokunulmaz.", "App caches and Xcode DerivedData. Running apps are left alone.")
        status.stringValue = L("En büyük dosyalar", "Largest files")
        drop.onDrop = { [weak self] in self?.trash(droppedURLs($0)) }
        table.setDraggingSourceOperationMask([.copy, .delete], forLocal: false)
        measure()
        if Date().timeIntervalSince(Self.scannedAt) > 300 { scan() } else { scanFinished() }
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Tek tık temizlik

    private func running() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.flatMap { [$0.bundleIdentifier, $0.localizedName].compactMap { $0 } })
    }

    private func measure() {
        let apps = running()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let cleaner = Cleaner(home: home)
            let size = cleaner.size(cleaner.targets(running: apps))
            DispatchQueue.main.async {
                let worth = size >= 1_000_000
                self?.pill.title = worth ? L("Temizle", "Clean") + " · \(bytes(size))" : L("Mac'in temiz ✓", "Your Mac is clean ✓")
                self?.pill.isEnabled = worth
            }
        }
    }

    override func pillPressed() {
        pill.isEnabled = false
        pill.title = L("Temizleniyor…", "Cleaning…")
        let apps = running()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let cleaner = Cleaner(home: home)
            let freed = cleaner.clean(cleaner.targets(running: apps))
            DispatchQueue.main.async {
                self?.pill.title = L("\(bytes(freed)) temizlendi ✓", "\(bytes(freed)) cleaned ✓")
                self?.onDiskChange?()
            }
        }
    }

    // MARK: Büyük dosyalar

    private func scan() {
        spinner.startAnimation(nil)
        guard !Self.scanning else { return waitForScan() }
        Self.scanning = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = Scanner.biggest(in: home)
            DispatchQueue.main.async {
                Self.files = found
                Self.scannedAt = Date()
                Self.scanning = false
                self?.scanFinished()
            }
        }
    }

    /// Panel tarama sürerken kapatılıp açıldıysa süren taramanın sonucunu bekler.
    private func waitForScan() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            Self.scanning ? self.waitForScan() : self.scanFinished()
        }
    }

    private func scanFinished() {
        spinner.stopAnimation(nil)
        if Self.files.isEmpty { status.stringValue = L("50 MB'tan büyük dosya yok", "No files larger than 50 MB") }
        table.reloadData()
    }

    func trash(_ urls: [URL]) {
        let sizes = Dictionary(Self.files.map { ($0.path, $0.size) }, uniquingKeysWith: { a, _ in a })
        moveToTrash(urls) { [weak self] moved, error in
            let paths = Set(moved.map(\.path))
            let gone = IndexSet(Self.files.indices.filter { paths.contains(Self.files[$0].path) })
            Self.files.removeAll { paths.contains($0.path) }
            guard let self else { return }
            self.table.removeRows(at: gone, withAnimation: [.effectFade, .slideUp])
            if let error {
                self.status.stringValue = error.localizedDescription
                self.status.toolTip = error.localizedDescription
            } else {
                let total = paths.reduce(0) { $0 + (sizes[$1] ?? 0) }
                self.status.stringValue = L("\(moved.count) öğe çöpe taşındı", "\(moved.count) item\(moved.count == 1 ? "" : "s") moved to Trash") + (total > 0 ? " · \(bytes(total))" : "")
            }
        }
    }

    // MARK: Liste

    override func open(row: Int) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: Self.files[row].path)])
    }
    override var count: Int { Self.files.count }
    override func fill(_ cell: ItemCell, row: Int) {
        let f = Self.files[row], path = f.path as NSString
        cell.show(icon: fileIcon(path.pathExtension), title: path.lastPathComponent,
                  detail: path.deletingLastPathComponent.replacingOccurrences(of: home, with: "~"),
                  size: bytes(f.size), share: Double(f.size) / Double(max(1, Self.files[0].size)))
        cell.toolTip = f.path
    }
    override func dragItem(row: Int) -> NSPasteboardWriting? { NSURL(fileURLWithPath: Self.files[row].path) }

    /// Dock'taki Çöp Sepeti'ne bırakılınca silmeyi kaynak uygulama yapar.
    override func dragEnded(_ s: NSDraggingSession, _ operation: NSDragOperation) {
        guard operation == .delete else { return }
        trash(s.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? [])
    }
}
