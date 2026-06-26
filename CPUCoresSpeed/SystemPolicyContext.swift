import Foundation
import IOKit.ps

/// macOS power/GPU policy knobs useful for future ML (idle-save vs thermal throttle vs settings).
enum SystemPolicyContext {
    struct Snapshot {
        var gpuSwitchAC: Int?
        var gpuSwitchBattery: Int?
        var batteryPercent: Double?
        var batteryCharging: Bool?
    }

    private static var cached: (snapshot: Snapshot, at: Date)?
    private static let cacheTTL: TimeInterval = 30

    static func currentSnapshot() -> Snapshot {
        if let cached, Date().timeIntervalSince(cached.at) < cacheTTL {
            return cached.snapshot
        }
        let snapshot = readSnapshot()
        cached = (snapshot, Date())
        return snapshot
    }

    static func gpuSwitchLabel(_ value: Int?) -> String {
        SystemPolicyParser.gpuSwitchLabel(value)
    }

    private static func readSnapshot() -> Snapshot {
        var snapshot = Snapshot()
        let modes = parsePmsetGPUSwitch()
        snapshot.gpuSwitchAC = modes.ac
        snapshot.gpuSwitchBattery = modes.battery

        if let battery = readBattery() {
            snapshot.batteryPercent = battery.percent
            snapshot.batteryCharging = battery.charging
        }
        return snapshot
    }

    private static func parsePmsetGPUSwitch() -> (ac: Int?, battery: Int?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "custom"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return (nil, nil)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return (nil, nil) }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else { return (nil, nil) }
        return SystemPolicyParser.parsePmsetCustomOutput(text)
    }

    private static func readBattery() -> (percent: Double, charging: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            else { continue }

            let isPresent = description[kIOPSIsPresentKey] as? Bool ?? false
            guard isPresent else { continue }

            let current = description[kIOPSCurrentCapacityKey] as? Int
            let max = description[kIOPSMaxCapacityKey] as? Int
            guard let current, let max, max > 0, current >= 0 else { continue }

            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            let percent = (Double(current) / Double(max)) * 100
            return (percent, charging)
        }

        return nil
    }
}