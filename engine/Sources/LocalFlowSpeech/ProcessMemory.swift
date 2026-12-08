import Darwin

public enum ProcessMemory {
    /// Physical footprint of this process in bytes, as `footprint` and Activity Monitor report it.
    public static var footprint: UInt64 { read().footprint }

    /// Footprint plus the separately counted Neural Engine ledger.
    public static func read() -> (footprint: UInt64, neural: UInt64) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }
        return (info.phys_footprint, UInt64(max(0, info.ledger_tag_neural_footprint + info.ledger_tag_neural_nofootprint)))
    }
}
