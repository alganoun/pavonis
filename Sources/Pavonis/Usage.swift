import Darwin
import Foundation
import IOKit

/// What this process uses, for measurements.
enum Usage {
    /// Processor time since launch, in seconds.
    static func cpuTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    /// Since launch: seconds of processor, seconds of graphics card, and times that a processor was woken up.
    static func sample() -> (cpu: Double, gpu: Double, wakeUps: Double) {
        var usage = rusage_info_v4()
        withUnsafeMutablePointer(to: &usage) {
            _ = $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return (
            cpuTime(), gpuTime(), Double(usage.ri_interrupt_wkups)
        )
    }

    /// From the driver of the graphics card, which counts for each program: `task_info` always says 0 on Apple silicon.
    private static func gpuTime() -> Double {
        func each(_ iterator: io_iterator_t, _ body: (io_registry_entry_t) -> Void) {
            while case let entry = IOIteratorNext(iterator), entry != 0 {
                body(entry)
                IOObjectRelease(entry)
            }
            IOObjectRelease(iterator)
        }
        var (cards, nanoseconds) = (io_iterator_t(), 0.0)
        IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &cards)
        each(cards) { card in
            var clients = io_iterator_t()
            IORegistryEntryGetChildIterator(card, kIOServicePlane, &clients)
            each(clients) { client in
                func value(_ key: String) -> Any? {
                    IORegistryEntryCreateCFProperty(client, key as CFString, nil, 0)?.takeRetainedValue()
                }
                guard (value("IOUserClientCreator") as? String)?.hasPrefix("pid \(getpid()),") == true else { return }
                for queue in value("AppUsage") as? [[String: Any]] ?? [] {
                    nanoseconds += (queue["accumulatedGPUTime"] as? NSNumber)?.doubleValue ?? 0
                }
            }
        }
        return nanoseconds / 1e9
    }

    /// Memory as Activity Monitor counts it, in megabytes.
    static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}
