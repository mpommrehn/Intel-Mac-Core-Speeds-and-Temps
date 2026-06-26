import AppKit
import SwiftUI

if CommandLine.arguments.contains("--probe-detail") {
    let uid = getuid()
    if let reading = PrivilegedSnapshotReader.readSnapshot(uid: uid) {
        var snapshot = reading.snapshot
        xcpm_print_snapshot_debug(&snapshot, reading.result)
        exit(0)
    }

    if geteuid() == 0 {
        var snapshot = XCPMSnapshot()
        let result = xcpm_read_snapshot(&snapshot)
        xcpm_print_snapshot_debug(&snapshot, result)
        exit(0)
    }

    fputs("CPUCoresSpeed --probe-detail requires the installed helper or root access\n", stderr)
    exit(1)
}

if CommandLine.arguments.contains("--probe") {
    let uid = getuid()
    if let reading = PrivilegedSnapshotReader.readSnapshot(uid: uid) {
        let snapshot = reading.snapshot
        print("ok cores=\(snapshot.core_count) package=\(snapshot.package_frequency_mhz)")
        exit(0)
    }

    if geteuid() != 0 {
        var snapshot = XCPMSnapshot()
        let result = xcpm_read_snapshot(&snapshot)
        if result != 0 {
            fputs("xcpm_read_snapshot failed: \(result)\n", stderr)
            exit(result)
        }
        print("ok cores=\(snapshot.core_count) package=\(snapshot.package_frequency_mhz)")
        exit(0)
    }

    fputs("CPUCoresSpeed probe requires the installed helper or root access\n", stderr)
    exit(1)
}

if let calibrationArg = CommandLine.arguments.first(where: { $0.hasPrefix("--calibration-record=") }) {
    let seconds = Int(calibrationArg.replacingOccurrences(of: "--calibration-record=", with: "")) ?? 120
    let output = CommandLine.arguments.first(where: { $0.hasPrefix("--output=") })?
        .replacingOccurrences(of: "--output=", with: "")
    runMainActorCLI {
        await LoadTestSession.recordCalibration(seconds: seconds, outputPath: output)
    }
}

if let loadTestArg = CommandLine.arguments.first(where: { $0.hasPrefix("--load-test=") }) {
    let seconds = Int(loadTestArg.replacingOccurrences(of: "--load-test=", with: "")) ?? 120
    let output = CommandLine.arguments.first(where: { $0.hasPrefix("--output=") })?
        .replacingOccurrences(of: "--output=", with: "")
        ?? "/tmp/CPUCoresSpeed-loadtest.csv"
    runMainActorCLI {
        await LoadTestSession.run(seconds: seconds, outputPath: output)
    }
}

if let stressArg = CommandLine.arguments.first(where: { $0.hasPrefix("--helper-stress=") }) {
    let iterations = Int(stressArg.replacingOccurrences(of: "--helper-stress=", with: "")) ?? 1000
    runMainActorCLI {
        await HelperStressSession.run(iterations: iterations)
    }
}

if CommandLine.arguments.contains("--probe-smc") {
    var thermal = SMCThermalSnapshot()
    if smc_thermal_read(&thermal) {
        print("smc ok avg=\(thermal.cpu_average_celsius) proximity=\(thermal.cpu_proximity_celsius) fans=\(thermal.fan_count)")
        for index in 0..<Int(thermal.fan_count) {
            let label = String(cString: smc_snapshot_fan_label(&thermal, Int32(index)))
            let rpm = smc_snapshot_fan_rpm(&thermal, Int32(index))
            let maxRpm = smc_snapshot_fan_max_rpm(&thermal, Int32(index))
            let pct = maxRpm > 0 ? Int((rpm / maxRpm) * 100) : 0
            print("  fan \(index) \(label)=\(rpm) RPM (\(pct)% of \(maxRpm) max)")
        }
        exit(0)
    }
    fputs("smc_thermal_read failed\n", stderr)
    exit(1)
}

func runMainActorCLI(_ body: @MainActor @escaping () async -> Void) {
    Task { @MainActor in
        await body()
        exit(0)
    }
    RunLoop.main.run()
}

CPUCoresSpeedApp.main()