import Foundation

// Yalnızca geçici, sahte bir ev klasöründe çalışır.
let fm = FileManager.default
let home = fm.temporaryDirectory.resolvingSymlinksInPath().path + "/macclean-test-\(getpid())"
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "✓" : "✗", what); if !ok { failures += 1 } }
func make(_ rel: String, mb: Int) {
    let p = home + "/" + rel
    try! fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! Data(repeating: 7, count: mb * 1_000_000).write(to: URL(fileURLWithPath: p))
}
func exists(_ rel: String) -> Bool { fm.fileExists(atPath: home + "/" + rel) }

make("Movies/a.mov", mb: 9)
make("Downloads/deep/b.dmg", mb: 6)
make("Documents/c.zip", mb: 3)
make("Documents/small.txt", mb: 1)
make("Library/big.raw", mb: 20)
make(".hidden/big", mb: 20)
make("Pictures/X.photoslibrary/orig", mb: 20)
make("Library/Caches/com.foo.idle/x/y", mb: 2)
make("Library/Caches/com.foo.running/x", mb: 2)
make("Library/Caches/com.apple.Safari/x", mb: 2)
make("Library/Caches/JetBrains/LocalHistory", mb: 2)
make("Library/Caches/Google/Chrome/x", mb: 2)
make("Library/Caches/Google/AndroidStudio/x", mb: 2)
make("Library/Caches/Homebrew/x", mb: 2)
make("Library/Developer/Xcode/DerivedData/p/x", mb: 2)
make("Precious/keep", mb: 1)
try! fm.createSymbolicLink(atPath: home + "/Library/Caches/com.link.dir", withDestinationPath: home + "/Precious")
try! fm.createSymbolicLink(atPath: home + "/Library/Caches/Homebrew/link", withDestinationPath: home + "/Precious")

func names(_ l: Int) -> [String] {
    Scanner.biggest(in: home, limit: l, minSize: 2_000_000).map { ($0.path as NSString).lastPathComponent }
}
check(names(50) == ["a.mov", "b.dmg", "c.zip"], "sıralama, eşik; Library/gizli/paket atlanır")
check(names(2) == ["a.mov", "b.dmg"], "limit")

let c = Cleaner(home: home)
let chromeOpen = c.targets(running: ["com.google.Chrome", "Google Chrome", "com.apple.dt.Xcode"])
check(!chromeOpen.contains { $0.hasSuffix("Google/Chrome") || $0.hasSuffix("DerivedData") }, "açık Chrome ve Xcode atlanır")

let t = c.targets(running: ["com.foo.running"])
let size = c.size(t)
check(size >= 8_000_000 && size < 9_000_000, "ölçüm yalnızca 4 hedefi sayar (\(size))")
check(c.clean(t) == size, "açılan alan ölçümle aynı")
check(!exists("Library/Caches/com.foo.idle/x") && !exists("Library/Caches/Google/Chrome/x")
      && !exists("Library/Caches/Homebrew/x") && !exists("Library/Developer/Xcode/DerivedData/p"), "hedefler silindi")
check(exists("Library/Caches/com.foo.running/x"), "açık uygulama korunur")
check(exists("Library/Caches/com.apple.Safari/x"), "Apple önbelleği korunur")
check(exists("Library/Caches/JetBrains/LocalHistory") && exists("Library/Caches/Google/AndroidStudio/x"), "bilinmeyenler korunur")
check(exists("Precious/keep"), "sembolik bağlantı hedefi korunur")

func prot(_ p: String) -> Bool { isProtected(URL(fileURLWithPath: p), home: home) }
check(prot(home) && prot(home + "/Documents") && prot("/Applications") && prot("/Volumes/USB") && prot("/System/x"), "korunan klasörler")
check(!prot(home + "/Documents/c.zip") && !prot("/Applications/Foo.app") && !prot("/Volumes/USB/a.mov"), "normal öğeler serbest")

// Aynı klasör farklı yazılışlarla verilince de korunmalı.
let alias = home + "-alias"
try! fm.createSymbolicLink(atPath: alias, withDestinationPath: home)
check(prot(alias + "/Documents") && isProtected(URL(fileURLWithPath: home + "/Documents"), home: alias), "takma ad üzerinden ana klasör korunur")
let tmpHome = "/private/tmp/macclean-test-\(getpid())"
try! fm.createDirectory(atPath: tmpHome + "/Documents", withIntermediateDirectories: true)
try! Data([1]).write(to: URL(fileURLWithPath: tmpHome + "/a.mov"))
for h in [tmpHome, String(tmpHome.dropFirst(8))] {
    for d in [tmpHome, String(tmpHome.dropFirst(8))] {
        check(isProtected(URL(fileURLWithPath: d), home: h) && isProtected(URL(fileURLWithPath: d + "/Documents"), home: h)
              && !isProtected(URL(fileURLWithPath: d + "/a.mov"), home: h), "/tmp ile /private/tmp eşdeğer")
    }
}
check(prot("/Users") && prot("/"), "ev klasörünün üstü korunur")
try? fm.removeItem(atPath: tmpHome)
try? fm.removeItem(atPath: alias)


check(arranged(["a", "b", "c", "d"], by: ["c", "x", "a"]) == [2, 0, 1, 3] && arranged(["a", "a"], by: []) == [0, 1], "ikon sırası")

var heavy = Usage(key: "/A.app", name: "A", path: "/A.app", pids: [10, 11], size: 900_000_000, cpu: 0.02)
func unused(_ u: Usage, _ metric: Metric = .memory, idle: TimeInterval = 7200, in c: Set<String> = ["/A.app"],
            busy: Set<pid_t> = [], ignored: [String] = []) -> Bool {
    SmartClean.isUnused(u, metric: metric, idle: idle, candidates: c, busy: busy, ignored: ignored)
}
check(unused(heavy), "boşta duran ağır uygulama önerilir")
check(!unused(heavy, idle: 3000) && !unused(heavy, in: []) && !unused(heavy, busy: [11])
      && !unused(heavy, ignored: ["/A.app"]) && !unused(heavy, .cpu), "yeni kullanılan, öndeki, meşgul, önerilmeyen ve CPU'su düşük olan önerilmez")
heavy.hostsCommands = true
check(!unused(heavy), "içinde komut çalışan önerilmez")

try? fm.removeItem(atPath: home)
print(failures == 0 ? "Tüm testler geçti" : "\(failures) test başarısız")
exit(failures == 0 ? 0 : 1)
