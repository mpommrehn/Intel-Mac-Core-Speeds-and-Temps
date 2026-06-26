import Foundation

enum TelemetrySchema {
    static let version = 2

    static let csvHeader = [
        "schema_version",
        "timestamp_iso",
        "unix_ms",
        "session_id",
        "machine_model",
        "low_power_mode",
        "on_ac_power",
        "gpu_switch_ac",
        "gpu_switch_battery",
        "battery_pct",
        "battery_charging",
        "has_admin_access",
        "helper_installed",
        "package_mhz",
        "min_core_mhz",
        "base_mhz",
        "max_turbo_mhz",
        "package_pct_base",
        "min_core_pct_base",
        "peak_util_pct",
        "avg_util_pct",
        "cores_below_base",
        "performance_state",
        "cpu_avg_c",
        "cpu_prox_c",
        "cpu_max_peci_c",
        "gpu_discrete_c",
        "gpu_prox_c",
        "amd_clock_mhz",
        "amd_util_pct",
        "amd_power_w",
        "amd_max_mhz",
        "amd_throttled",
        "gpu_power_state",
        "igpu_util_pct",
        "igpu_gt_power_w",
        "system_dc_w",
        "wall_est_w",
        "cpu_package_w",
        "cpu_core_w",
        "dram_w",
        "cpu_active_limits",
        "fan0_rpm",
        "fan1_rpm",
        "fan0_pct_max",
        "fan1_pct_max",
        "fans_at_max",
        "label_idle_saving",
        "label_thermal_concern",
        "label_gpu_heat_limited",
    ].joined(separator: ",")
}

enum TelemetryFormatting {
    static func formatDouble(_ value: Double?) -> String {
        guard let value else { return "" }
        return String(format: "%.2f", value)
    }

    static func formatDouble(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    static func formatInt(_ value: Int?) -> String {
        guard let value else { return "" }
        return String(value)
    }

    static func formatBool(_ value: Bool) -> String {
        value ? "1" : "0"
    }

    static func formatBoolOptional(_ value: Bool?) -> String {
        guard let value else { return "" }
        return formatBool(value)
    }

    static func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    static func joinFields(_ fields: [String]) -> String {
        fields.joined(separator: ",")
    }

    static func columnCount(in csvLine: String) -> Int {
        var count = 0
        var inQuotes = false
        for char in csvLine {
            if char == "\"" {
                inQuotes.toggle()
            } else if char == "," && !inQuotes {
                count += 1
            }
        }
        return count + 1
    }
}