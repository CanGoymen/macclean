import Foundation
import IOKit

/// CPU (çekirdek başına) ve RAM kullanımı, 0...1. Yalnızca panel açıkken örneklenir.
final class Stats {
    private var last: [(busy: UInt64, total: UInt64)] = []
    private let host = mach_host_self()

    /// Önceki çağrıdan bu yana çekirdek başına doluluk. İlk çağrı yalnızca başlangıç noktasıdır.
    func cores() -> [Double] {
        var count: natural_t = 0, info: processor_info_array_t?, size: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(size) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        let now: [(busy: UInt64, total: UInt64)] = (0..<Int(count)).map { cpu in
            func ticks(_ state: Int32) -> UInt64 {
                UInt64(UInt32(bitPattern: info[cpu * Int(CPU_STATE_MAX) + Int(state)]))
            }
            let busy = ticks(CPU_STATE_USER) + ticks(CPU_STATE_SYSTEM) + ticks(CPU_STATE_NICE)
            return (busy, busy + ticks(CPU_STATE_IDLE))
        }
        defer { last = now }
        guard last.count == now.count else { return now.map { _ in 0 } }
        return zip(now, last).map { n, l in
            n.total > l.total && n.busy >= l.busy ? Double(n.busy - l.busy) / Double(n.total - l.total) : 0
        }
    }

    /// Ekran kartı doluluğu, sürücünün kendi bildirdiği değer.
    func gpu() -> Double {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(iterator) }
        var highest = 0.0
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any]
            if let used = stats?["Device Utilization %"] as? NSNumber { highest = max(highest, used.doubleValue / 100) }
        }
        return min(1, highest)
    }

    /// Etkinlik Monitörü'ndeki "kullanılan bellek": uygulama + bağlı + sıkıştırılmış.
    func memory() -> Double {
        var vm = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &size)
            }
        }
        guard ok == KERN_SUCCESS else { return 0 }
        let pages = Int64(vm.internal_page_count) - Int64(vm.purgeable_count)
            + Int64(vm.wire_count) + Int64(vm.compressor_page_count)
        return min(1, max(0, Double(pages) * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory)))
    }
}
