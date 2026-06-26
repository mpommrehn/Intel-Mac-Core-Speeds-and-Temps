import Darwin
import Foundation

/// Rich per-tick telemetry for future ML: distinguish idle power-save vs thermal self-protection.
enum TelemetryCalibrationSample {
    static let schemaVersion = TelemetrySchema.version
    static let csvHeader = TelemetrySchema.csvHeader

    @MainActor
    static func csvRow(from viewModel: CoreFrequencyViewModel, at date: Date = Date()) -> String {
        let iso = ISO8601DateFormatter().string(from: date)
        let unixMs = Int64(date.timeIntervalSince1970 * 1000)
        let base = viewModel.baseMHz
        let packagePct = base > 0 ? (viewModel.packageMHz / base) * 100 : 0
        let minPct = base > 0 ? (viewModel.minCoreMHz / base) * 100 : 0
        let state = viewModel.performanceState
        let idleSaving = state == .idleSaving
        let thermalConcern = state.isThermalConcern
        let gpuHeatLimited = viewModel.gpuThrottled || viewModel.gpuPowerState == .limited
        let policy = SystemPolicyContext.currentSnapshot()

        let fan0 = viewModel.fans.first
        let fan1 = viewModel.fans.count > 1 ? viewModel.fans[1] : nil
        let fansAtMax = FanReading.fansAtMax(viewModel.fans)

        let fields: [String] = [
            String(schemaVersion),
            TelemetryFormatting.csvEscape(iso),
            String(unixMs),
            TelemetryFormatting.csvEscape(viewModel.calibrationSessionID),
            TelemetryFormatting.csvEscape(SystemContext.machineModel),
            TelemetryFormatting.formatBool(SystemContext.lowPowerModeEnabled),
            TelemetryFormatting.formatBool(viewModel.systemOnAC),
            TelemetryFormatting.formatInt(policy.gpuSwitchAC),
            TelemetryFormatting.formatInt(policy.gpuSwitchBattery),
            TelemetryFormatting.formatDouble(policy.batteryPercent),
            TelemetryFormatting.formatBoolOptional(policy.batteryCharging),
            TelemetryFormatting.formatBool(viewModel.hasAccess),
            TelemetryFormatting.formatBool(PrivilegedSnapshotReader.isInstalled()),
            TelemetryFormatting.formatDouble(viewModel.packageMHz),
            TelemetryFormatting.formatDouble(viewModel.minCoreMHz),
            TelemetryFormatting.formatDouble(viewModel.baseMHz),
            TelemetryFormatting.formatDouble(viewModel.maxTurboMHz),
            TelemetryFormatting.formatDouble(packagePct),
            TelemetryFormatting.formatDouble(minPct),
            TelemetryFormatting.formatDouble(viewModel.peakThreadUtilization * 100),
            TelemetryFormatting.formatDouble(viewModel.averageThreadUtilization * 100),
            String(viewModel.coresBelowBaseCount),
            TelemetryFormatting.csvEscape(state.rawValue),
            TelemetryFormatting.formatDouble(viewModel.cpuAverageTempC),
            TelemetryFormatting.formatDouble(viewModel.cpuProximityTempC),
            TelemetryFormatting.formatDouble(viewModel.cpuMaxTempC),
            TelemetryFormatting.formatDouble(viewModel.gpuDiscreteTempC),
            TelemetryFormatting.formatDouble(viewModel.gpuProximityTempC),
            TelemetryFormatting.formatDouble(viewModel.gpuDiscreteClockMHz),
            TelemetryFormatting.formatDouble(viewModel.gpuDiscreteUtilization),
            TelemetryFormatting.formatDouble(viewModel.gpuDiscretePowerW),
            TelemetryFormatting.formatDouble(viewModel.gpuDiscreteMaxMHz),
            TelemetryFormatting.formatBool(viewModel.gpuThrottled),
            TelemetryFormatting.csvEscape(viewModel.gpuPowerState.rawValue),
            TelemetryFormatting.formatDouble(viewModel.gpuIntegratedUtilization),
            TelemetryFormatting.formatDouble(viewModel.igpuPowerW),
            TelemetryFormatting.formatDouble(viewModel.systemPowerW),
            TelemetryFormatting.formatDouble(viewModel.wallPowerW),
            TelemetryFormatting.formatDouble(viewModel.cpuPackagePowerW),
            TelemetryFormatting.formatDouble(viewModel.cpuCorePowerW),
            TelemetryFormatting.formatDouble(viewModel.dramPowerW),
            TelemetryFormatting.csvEscape(viewModel.cpuActiveLimits),
            TelemetryFormatting.formatDouble(fan0?.rpm),
            TelemetryFormatting.formatDouble(fan1?.rpm),
            TelemetryFormatting.formatDouble(fan0.map { $0.percentOfMax * 100 }),
            TelemetryFormatting.formatDouble(fan1.map { $0.percentOfMax * 100 }),
            TelemetryFormatting.formatBool(fansAtMax),
            TelemetryFormatting.formatBool(idleSaving),
            TelemetryFormatting.formatBool(thermalConcern),
            TelemetryFormatting.formatBool(gpuHeatLimited),
        ]
        return TelemetryFormatting.joinFields(fields)
    }

    static func csvRow(from sample: ThrottleHistorySample, baseMHz: Double, maxTurboMHz: Double, gpuMaxMHz: Double, sessionID: String) -> String {
        let iso = ISO8601DateFormatter().string(from: sample.recordedAt)
        let unixMs = Int64(sample.recordedAt.timeIntervalSince1970 * 1000)
        let packagePct = baseMHz > 0 ? (sample.packageMHz / baseMHz) * 100 : 0
        let minPct = baseMHz > 0 ? (sample.minCoreMHz / baseMHz) * 100 : 0
        let idleSaving = sample.performanceState == .idleSaving
        let thermalConcern = sample.performanceState.isThermalConcern
        let gpuHeatLimited = sample.amdThrottled || sample.gpuPowerState == .limited
        let policy = SystemPolicyContext.currentSnapshot()

        let fields: [String] = [
            String(schemaVersion),
            TelemetryFormatting.csvEscape(iso),
            String(unixMs),
            TelemetryFormatting.csvEscape(sessionID),
            TelemetryFormatting.csvEscape(SystemContext.machineModel),
            TelemetryFormatting.formatBool(sample.lowPowerMode),
            TelemetryFormatting.formatBool(sample.onAC),
            TelemetryFormatting.formatInt(policy.gpuSwitchAC),
            TelemetryFormatting.formatInt(policy.gpuSwitchBattery),
            TelemetryFormatting.formatDouble(policy.batteryPercent),
            TelemetryFormatting.formatBoolOptional(policy.batteryCharging),
            "", "",
            TelemetryFormatting.formatDouble(sample.packageMHz),
            TelemetryFormatting.formatDouble(sample.minCoreMHz),
            TelemetryFormatting.formatDouble(baseMHz),
            TelemetryFormatting.formatDouble(maxTurboMHz),
            TelemetryFormatting.formatDouble(packagePct),
            TelemetryFormatting.formatDouble(minPct),
            TelemetryFormatting.formatDouble(sample.peakUtilization * 100),
            TelemetryFormatting.formatDouble(sample.averageUtilization * 100),
            "",
            TelemetryFormatting.csvEscape(sample.performanceState.rawValue),
            TelemetryFormatting.formatDouble(sample.cpuAverageTempC),
            TelemetryFormatting.formatDouble(sample.cpuProximityTempC),
            TelemetryFormatting.formatDouble(sample.cpuMaxTempC),
            "",
            "",
            TelemetryFormatting.formatDouble(sample.gpuClockMHz),
            TelemetryFormatting.formatDouble(sample.gpuUtilization),
            TelemetryFormatting.formatDouble(sample.gpuDiscretePowerW),
            TelemetryFormatting.formatDouble(gpuMaxMHz),
            TelemetryFormatting.formatBool(sample.amdThrottled),
            TelemetryFormatting.csvEscape(sample.gpuPowerState.rawValue),
            TelemetryFormatting.formatDouble(sample.igpuUtilization),
            TelemetryFormatting.formatDouble(sample.igpuPowerW),
            TelemetryFormatting.formatDouble(sample.systemPowerW),
            TelemetryFormatting.formatDouble(sample.wallPowerW),
            TelemetryFormatting.formatDouble(sample.cpuPackagePowerW),
            "", "",
            TelemetryFormatting.csvEscape(sample.cpuActiveLimits),
            "",
            "",
            TelemetryFormatting.formatDouble(sample.fan0PctMax.map { $0 * 100 }),
            TelemetryFormatting.formatDouble(sample.fan1PctMax.map { $0 * 100 }),
            TelemetryFormatting.formatBool(sample.fansAtMax),
            TelemetryFormatting.formatBool(idleSaving),
            TelemetryFormatting.formatBool(thermalConcern),
            TelemetryFormatting.formatBool(gpuHeatLimited),
        ]
        return TelemetryFormatting.joinFields(fields)
    }
}

enum SystemContext {
    private static let machine: String = {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "unknown" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "unknown" }
        return String(cString: buffer)
    }()

    static var machineModel: String { machine }

    static var lowPowerModeEnabled: Bool {
        if #available(macOS 12.0, *) {
            return ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        return false
    }
}