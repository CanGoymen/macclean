import CoreAudio
import Foundation
import IOKit.pwr_mgt

/// Şu an iş yapan işlemler: ses çalan/kaydeden ya da Mac'i uyanık tutan (görüşme, dışa aktarma, indirme).
enum Busy {
    static func pids() -> Set<pid_t> { awake().union(audio()) }

    private static func awake() -> Set<pid_t> {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
              let all = raw?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        var result: Set<pid_t> = []
        for (pid, list) in all {
            for a in list where (a[kIOPMAssertionLevelKey] as? Int ?? 0) != 0 {
                result.insert(pid.int32Value)
                // Sistem bir uygulama adına tutuyorsa asıl sahibi budur.
                if let owner = a["AssertionOnBehalfOfPID"] as? NSNumber { result.insert(owner.int32Value) }
            }
        }
        return result
    }

    private static func audio() -> Set<pid_t> {
        guard #available(macOS 14.2, *) else { return [] }
        func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        }
        var list = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.stride)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &objects) == noErr else { return [] }
        var result: Set<pid_t> = []
        for object in objects {
            var running: UInt32 = 0, pid: pid_t = 0
            var a = address(kAudioProcessPropertyIsRunning), n = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(object, &a, 0, nil, &n, &running) == noErr, running != 0 else { continue }
            a = address(kAudioProcessPropertyPID)
            n = UInt32(MemoryLayout<pid_t>.size)
            if AudioObjectGetPropertyData(object, &a, 0, nil, &n, &pid) == noErr { result.insert(pid) }
        }
        return result
    }
}
