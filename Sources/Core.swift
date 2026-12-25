import Foundation

struct BigFile: Equatable {
    let path: String
    let size: Int64
}

/// Kullanıcının ev klasöründeki en büyük dosyaları bulur. fts(3) dosyaları tek tek
/// akıttığı için milyonlarca dosyada bile bellekte yalnızca ilk `limit` kayıt durur.
enum Scanner {
    /// İçine girilmeyen paketler: içinden dosya silmek kütüphaneyi/uygulamayı bozar.
    private static let packages: Set<String> = [
        "app", "framework", "bundle", "photoslibrary", "musiclibrary", "tvlibrary",
        "imovielibrary", "fcpbundle", "logicx", "band", "aplibrary", "lrdata", "lrlibrary",
        "sparsebundle", "xcarchive", "pvm", "vmwarevm", "utm", "backupbundle",
    ]
    private static let dataless: UInt32 = 0x4000_0000 // SF_DATALESS: yalnızca iCloud'da

    static func biggest(in root: String, limit: Int = 50, minSize: Int64 = 50_000_000) -> [BigFile] {
        var top: [BigFile] = [] // büyükten küçüğe sıralı
        let library = root + "/Library"
        walk(root) { ent, fts in
            let e = ent.pointee
            let isDir = Int32(e.fts_info) == FTS_D
            if e.fts_level > 0, isDir {
                let name = e.fts_path + (Int(e.fts_pathlen) - Int(e.fts_namelen))
                if name.pointee == 0x2E /* . */ || e.fts_statp.pointee.st_flags & dataless != 0 {
                    fts_set(fts, ent, FTS_SKIP)
                    return
                }
                let dir = String(cString: name)
                if packages.contains((dir as NSString).pathExtension.lowercased())
                    || (e.fts_level == 1 && root + "/" + dir == library) {
                    fts_set(fts, ent, FTS_SKIP)
                }
                return
            }
            guard Int32(e.fts_info) == FTS_F else { return }
            let size = Int64(e.fts_statp.pointee.st_blocks) * 512
            guard size >= minSize, top.count < limit || size > top[top.count - 1].size else { return }
            let i = top.firstIndex { $0.size < size } ?? top.count
            top.insert(BigFile(path: String(cString: e.fts_path), size: size), at: i)
            if top.count > limit { top.removeLast() }
        }
        return top
    }

    /// Diskte gerçekten kaplanan alan. Sembolik bağlantılar takip edilmez.
    static func diskUsage(_ path: String) -> Int64 {
        var total: Int64 = 0
        walk(path) { ent, _ in
            if Int32(ent.pointee.fts_info) == FTS_F {
                total += Int64(ent.pointee.fts_statp.pointee.st_blocks) * 512
            }
        }
        return total
    }

    private static func walk(_ path: String,
                             _ body: (UnsafeMutablePointer<FTSENT>, UnsafeMutablePointer<FTS>) -> Void) {
        guard let c = strdup(path) else { return }
        defer { free(c) }
        var argv: [UnsafeMutablePointer<CChar>?] = [c, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
        defer { fts_close(fts) }
        while let ent = fts_read(fts) { body(ent, fts) }
    }
}

/// Tek tık temizlik. Yalnızca yeniden oluşturulabilen önbellekleri siler.
struct Cleaner {
    let home: String

    /// Ters-DNS adı taşımayan ama güvenle silinebilen bilinen önbellekler. Listede olmayan
    /// hiçbir şeye dokunulmaz (ör. JetBrains yerel geçmişini Caches içinde tutar).
    private static let known = [
        "Homebrew", "Yarn", "pip", "pnpm", "node-gyp", "go-build", "typescript",
        "CocoaPods", "deno", "electron", "Google/Chrome", "Firefox", "Mozilla",
        "BraveSoftware", "Microsoft Edge", "Zed", "Sublime Text",
    ]

    /// `running`: açık uygulamaların paket kimlikleri ve adları. Onların önbelleği atlanır.
    func targets(running: Set<String>) -> [String] {
        let fm = FileManager.default
        let caches = home + "/Library/Caches"
        let active = Set(running.map { $0.lowercased() })

        var names = Self.known
        names += ((try? fm.contentsOfDirectory(atPath: caches)) ?? []).filter {
            $0.split(separator: ".").count >= 3 && !$0.hasPrefix(".")
                && !$0.lowercased().contains("com.apple.")
        }
        var result = names.filter { !Self.isActive($0, active) }.map { caches + "/" + $0 }
        if !active.contains("com.apple.dt.xcode") {
            result.append(home + "/Library/Developer/Xcode/DerivedData")
        }
        return result.filter(isRealDirectory)
    }

    func size(_ targets: [String]) -> Int64 { targets.reduce(0) { $0 + Scanner.diskUsage($1) } }

    /// Klasörlerin içini boşaltır, gerçekten açılan alanı döndürür.
    func clean(_ targets: [String]) -> Int64 {
        let fm = FileManager.default
        var freed: Int64 = 0
        for dir in targets where isRealDirectory(dir) {
            let before = Scanner.diskUsage(dir)
            for child in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] {
                try? fm.removeItem(atPath: dir + "/" + child)
            }
            freed += max(0, before - Scanner.diskUsage(dir))
        }
        return freed
    }

    private static func isActive(_ name: String, _ active: Set<String>) -> Bool {
        let n = name.lowercased()
        let last = n.split(separator: "/").last.map(String.init) ?? n
        return active.contains { a in
            a == n || a == last || a.hasPrefix(n + ".") || n.hasPrefix(a + ".")
                || a.hasSuffix("." + last) || a.hasSuffix(" " + last) || a.hasPrefix(last + " ")
        }
    }

    /// Sembolik bağlantı olan klasörler elenir; hedefleri başka yerde olabilir.
    private func isRealDirectory(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && st.st_mode & S_IFMT == S_IFDIR
    }
}

/// Aynı klasörün farklı yazılışlarını (/tmp ve /private/tmp, sembolik üst klasör) eşitler.
/// Son bileşen çözülmez: sürüklenen bir sembolik bağlantı, hedefi değil kendisidir.
private func canonical(_ path: String) -> String {
    let p = path as NSString
    guard path != "/", let r = realpath(p.deletingLastPathComponent, nil) else { return path }
    defer { free(r) }
    return (String(cString: r) as NSString).appendingPathComponent(p.lastPathComponent)
}

/// Sürüklenen öğe yanlışlıkla çöpe gitmemesi gereken bir klasör mü?
func isProtected(_ url: URL, home: String) -> Bool {
    let p = canonical(url.path), home = canonical(home)
    if p == home || home.hasPrefix(p + "/") { return true }
    if p.hasPrefix(home + "/") {
        let rel = p.dropFirst(home.count + 1)
        return rel == ".Trash" || rel.hasPrefix(".Trash/")
            || ["Library", "Documents", "Desktop", "Downloads", "Pictures", "Movies",
                "Music", "Applications", "Public"].contains(String(rel))
    }
    let parts = p.split(separator: "/")
    if parts.first == "Volumes" { return parts.count <= 2 }
    if parts.first == "private" { return parts.count <= 2 || parts[1] != "tmp" }
    return parts.count <= 1 || ["System", "usr", "bin", "sbin"].contains(String(parts[0]))
}

/// Kayıtlı sıraya göre dizilmiş indeksler. Kayıtta olmayanlar kendi sıralarıyla sona gelir.
func arranged(_ names: [String], by saved: [String]) -> [Int] {
    names.indices.sorted {
        let a = saved.firstIndex(of: names[$0]) ?? .max, b = saved.firstIndex(of: names[$1]) ?? .max
        return a == b ? $0 < $1 : a < b
    }
}
