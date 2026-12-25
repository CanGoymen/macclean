import Foundation
import IOKit

/// Çipin en sıcak noktası. Apple bu sensörler için açık bir arayüz sunmuyor; IOKit'in belgelenmemiş
/// işlevleri çalışma anında aranır, bulunamazsa sıcaklık gösterilmez.
final class Thermometer {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias Match = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias Services = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Property = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias Event = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double

    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }

    private let client: AnyObject // sensörler bu nesne yaşadıkça okunur
    private let sensors: [AnyObject]
    private let event: Event, value: Value

    init?() {
        guard let create = Self.symbol("IOHIDEventSystemClientCreate", Create.self),
              let match = Self.symbol("IOHIDEventSystemClientSetMatching", Match.self),
              let services = Self.symbol("IOHIDEventSystemClientCopyServices", Services.self),
              let property = Self.symbol("IOHIDServiceClientCopyProperty", Property.self),
              let event = Self.symbol("IOHIDServiceClientCopyEvent", Event.self),
              let value = Self.symbol("IOHIDEventGetFloatValue", Value.self),
              let client = create(nil)?.takeRetainedValue() else { return nil }
        _ = match(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        let all = services(client)?.takeRetainedValue() as? [AnyObject] ?? []
        sensors = all.filter {
            let name = property($0, "Product" as CFString)?.takeRetainedValue() as? String ?? ""
            return name.contains("tdie") || name.contains("MTR Temp") // yeni / eski Apple çipleri
        }
        guard !sensors.isEmpty else { return nil }
        self.client = client
        self.event = event
        self.value = value
    }

    func read() -> Double? {
        sensors.compactMap { event($0, 15, 0, 0)?.takeRetainedValue() }
            .map { value($0, 15 << 16) }.filter { $0 > 5 && $0 < 130 }.max()
    }
}

/// İşlem başına harcanan toplam GPU süresi (nanosaniye), sürücünün tuttuğu kayıttan.
enum GPUClients {
    static func times() -> [pid_t: UInt64] {
        var result: [pid_t: UInt64] = [:], drivers: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &drivers) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(drivers) }
        while case let driver = IOIteratorNext(drivers), driver != 0 {
            defer { IOObjectRelease(driver) }
            var clients: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(driver, kIOServicePlane, &clients) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(clients) }
            while case let c = IOIteratorNext(clients), c != 0 {
                defer { IOObjectRelease(c) }
                func read(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(c, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
                guard let who = read("IOUserClientCreator") as? String, who.hasPrefix("pid "), // "pid 123, Ad"
                      let pid = pid_t(who.dropFirst(4).prefix { $0.isNumber }),
                      let usage = read("AppUsage") as? [[String: Any]] else { continue }
                for u in usage { result[pid, default: 0] += (u["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0 }
            }
        }
        return result
    }
}
