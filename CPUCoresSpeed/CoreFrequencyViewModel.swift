import AppKit
import Foundation

struct LogicalThread: Identifiable {
    let id: Int
    let threadIndex: Int
    let megahertz: Double
    let utilization: Double
}

struct PhysicalCore: Identifiable {
    let id: Int
    let temperatureCelsius: Double?
    let threads: [LogicalThread]

    var megahertz: Double {
        threads.first?.megahertz ?? 0
    }

    var peakThreadUtilization: Double {
        threads.map(\.utilization).max() ?? 0
    }
}

enum GPUPowerState: String {
    case unavailable = "Unavailable"
    case asleep = "Asleep"
    case idle = "Idle"
    case active = "Active"
    case limited = "Limited"

    var headline: String {
        switch self {
        case .unavailable: return "No Data"
        case .asleep: return "GPU Asleep"
        case .idle: return "GPU Idle"
        case .active: return "GPU Active"
        case .limited: return "GPU Limited"
        }
    }

    var detail: String {
        switch self {
        case .unavailable:
            return "dGPU metrics unavailable"
        case .asleep:
            return "Powered down to save heat and battery"
        case .idle:
            return "Low clock with little load — normal power gating"
        case .active:
            return "Clock responding to demand"
        case .limited:
            return "Load is high but clock stayed low"
        }
    }
}

struct FanReading: Identifiable {
    let id: Int
    let label: String
    let rpm: Double
    let maxRPM: Double

    var percentOfMax: Double {
        guard maxRPM > 0, rpm > 0 else { return 0 }
        return min(rpm / maxRPM, 1.0)
    }

    static func fansAtMax(_ fans: [FanReading], threshold: Double = 0.90) -> Bool {
        let active = fans.filter { $0.rpm > 0 && $0.maxRPM > 0 }
        guard !active.isEmpty else { return false }
        return active.allSatisfy { $0.percentOfMax >= threshold }
    }
}

struct ThrottleHistorySample: Identifiable {
    let id: Int
    let recordedAt: Date
    let packageMHz: Double
    let minCoreMHz: Double
    let peakUtilization: Double
    let averageUtilization: Double
    let cpuAverageTempC: Double?
    let cpuProximityTempC: Double?
    let cpuMaxTempC: Double?
    let gpuClockMHz: Double?
    let gpuUtilization: Double?
    let gpuDiscretePowerW: Double?
    let igpuUtilization: Double?
    let igpuPowerW: Double?
    let systemPowerW: Double?
    let wallPowerW: Double?
    let cpuPackagePowerW: Double?
    let amdThrottled: Bool
    let gpuPowerState: GPUPowerState
    let cpuActiveLimits: String
    let fan0PctMax: Double?
    let fan1PctMax: Double?
    let fansAtMax: Bool
    let lowPowerMode: Bool
    let onAC: Bool
    let performanceState: PerformanceState
}

enum SparklineTimeScale: String, CaseIterable, Identifiable {
    case oneMinute = "1m"
    case fiveMinutes = "5m"
    case fifteenMinutes = "15m"
    case oneHour = "1h"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .oneMinute: return "1 min"
        case .fiveMinutes: return "5 min"
        case .fifteenMinutes: return "15 min"
        case .oneHour: return "1 hour"
        }
    }

    var sampleCapacity: Int {
        switch self {
        case .oneMinute: return 120
        case .fiveMinutes: return 600
        case .fifteenMinutes: return 1800
        case .oneHour: return 7200
        }
    }
}

@MainActor
final class CoreFrequencyViewModel: ObservableObject {
    @Published var physicalCores: [PhysicalCore] = []
    @Published var cpuBrand = ""
    @Published var baseMHz: Double = 0
    @Published var packageMHz: Double = 0
    @Published var maxTurboMHz: Double = 0
    @Published var physicalCoreCount = 0
    @Published var logicalCoreCount = 0
    @Published var isIntel = false
    @Published var hasAccess = false
    @Published var isMonitoring = false
    @Published var isGrantingAccess = false
    @Published var statusMessage = "Ready"
    @Published var lastUpdated = Date()

    @Published var cpuAverageTempC: Double?
    @Published var cpuProximityTempC: Double?
    @Published var cpuMaxTempC: Double?
    @Published var gpuDiscreteTempC: Double?
    @Published var gpuDiscreteName = "Discrete GPU"
    @Published var gpuProximityTempC: Double?
    @Published var fans: [FanReading] = []
    @Published var thermalAvailable = false
    @Published var throttleHistory: [ThrottleHistorySample] = []
    @Published var sparklineTimeScale: SparklineTimeScale = .oneMinute
    @Published var gpuDiscreteClockMHz: Double?
    @Published var gpuDiscreteUtilization: Double?
    @Published var gpuDiscretePowerW: Double?
    @Published var gpuDiscreteMaxMHz: Double = 1300
    @Published var gpuIntegratedUtilization: Double?
    @Published var gpuThrottled = false
    @Published var gpuPowerState: GPUPowerState = .unavailable
    @Published var gpuAvailable = false
    @Published var peakThreadUtilization: Double = 0

    @Published var systemPowerW: Double?
    @Published var wallPowerW: Double?
    @Published var systemCurrentA: Double?
    @Published var systemOnAC = false
    @Published var cpuPackagePowerW: Double?
    @Published var cpuCorePowerW: Double?
    @Published var igpuPowerW: Double?
    @Published var dramPowerW: Double?
    @Published var cpuActiveLimits = ""
    @Published var packagePowerAvailable = false
    @Published var calibrationLogURL: URL?
    @Published var calibrationRecordingEnabled = true

    /// Groups calibration rows per app launch for future ML training sets.
    let calibrationSessionID = UUID().uuidString

    private let throttleHistoryCapacity = 7200

    var visibleThrottleHistory: [ThrottleHistorySample] {
        let limit = sparklineTimeScale.sampleCapacity
        guard throttleHistory.count > limit else { return throttleHistory }
        return Array(throttleHistory.suffix(limit))
    }

    var averageThreadUtilization: Double {
        let threads = physicalCores.flatMap(\.threads)
        guard !threads.isEmpty else { return 0 }
        return threads.map(\.utilization).reduce(0, +) / Double(threads.count)
    }

    private func updateUtilizationMetrics() {
        let threads = physicalCores.flatMap(\.threads)
        guard !threads.isEmpty else {
            peakThreadUtilization = 0
            return
        }
        peakThreadUtilization = threads.map(\.utilization).max() ?? 0
    }

    var minCoreMHz: Double {
        physicalCores.map(\.megahertz).filter { $0 > 0 }.min() ?? 0
    }

    var coresBelowBaseCount: Int {
        guard baseMHz > 0 else { return 0 }
        return physicalCores.filter { $0.megahertz > 0 && $0.megahertz < baseMHz * 0.85 }.count
    }

    var performanceState: PerformanceState {
        PerformanceStateClassifier.classify(
            PerformanceInputs(
                baseMHz: baseMHz,
                packageMHz: packageMHz,
                minCoreMHz: minCoreMHz,
                peakUtil: peakThreadUtilization,
                avgUtil: averageThreadUtilization,
                cpuMaxTempC: cpuMaxTempC,
                cpuProximityTempC: cpuProximityTempC,
                fansAtMax: FanReading.fansAtMax(fans)
            )
        )
    }

    private var timer: Timer?
    private var usesInstalledHelper = false

    func start() {
        refresh()

        guard isIntel else {
            statusMessage = "This app only supports Intel Macs."
            return
        }

        if !hasAccess {
            statusMessage = "Administrator access is required to read live CPU frequencies."
            return
        }

        isMonitoring = true
        statusMessage = usesInstalledHelper
            ? "Monitoring live CPU frequencies via privileged helper"
            : "Monitoring live CPU frequencies"
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isMonitoring = false
        statusMessage = "Monitoring stopped"
    }

    func shutdownHelper() {
        stop()
        PrivilegedSnapshotReader.requestShutdown()
    }

    func requestAdministratorAccess() {
        guard !isGrantingAccess else { return }

        let uid = getuid()
        let logPath = PrivilegedSnapshotReader.installLogPath

        isGrantingAccess = true
        statusMessage = "Installing privileged helper…"

        Task.detached(priority: .userInitiated) { [logPath, uid] in
            let outcome = PrivilegedHelperInstaller.install(uid: uid)

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isGrantingAccess = false

                switch outcome {
                case .success(let method):
                    self.usesInstalledHelper = PrivilegedSnapshotReader.isInstalled()
                    self.hasAccess = PrivilegedSnapshotReader.isRunning(uid: uid)
                    if self.hasAccess {
                        self.statusMessage = "Privileged helper installed (\(method))"
                        self.start()
                    } else {
                        self.statusMessage = "Helper install failed. Check \(logPath)"
                    }
                case .cancelled:
                    self.statusMessage = "Administrator access was cancelled"
                case .failed(let message):
                    self.statusMessage = "Administrator access was not granted (\(message))"
                }
            }
        }
    }

    func refresh() {
        isIntel = xcpm_is_intel_mac()
        let uid = getuid()

        usesInstalledHelper = PrivilegedSnapshotReader.isInstalled()
        if usesInstalledHelper {
            hasAccess = PrivilegedSnapshotReader.isRunning(uid: uid)
        } else {
            hasAccess = xcpm_can_access()
        }

        var snapshot = XCPMSnapshot()
        var result: Int32 = 0

        if usesInstalledHelper {
            if hasAccess {
                if let reading = PrivilegedSnapshotReader.readSnapshot(uid: uid) {
                    snapshot = reading.snapshot
                    result = reading.result
                    applyPackagePowerSnapshot(reading.packagePower)
                } else {
                    hasAccess = false
                    statusMessage = "Privileged helper is unavailable. Tap Grant Admin Access again."
                }
            }
        } else if hasAccess {
            result = xcpm_read_snapshot(&snapshot)
        } else {
            applyPackagePowerSnapshot(PackagePowerSnapshot())
        }

        if hasAccess && result == 0 {
            applyFrequencySnapshot(snapshot)
        } else {
            ensurePhysicalCoreLayout()
        }

        applyThermalSnapshot()
        applyGPUSnapshot()
        applySystemPowerSnapshot()
        updateUtilizationMetrics()
        recordThrottleHistory()
        recordCalibrationTelemetry()

        if !isIntel {
            statusMessage = "Detected a non-Intel Mac. Live per-core Intel frequencies are unavailable."
            return
        }

        if result == EPERM && !usesInstalledHelper {
            statusMessage = "Tap Grant Admin Access to install the CPU frequency helper."
        } else if hasAccess && result != 0 {
            statusMessage = "Failed to read CPU frequencies (errno \(result))."
        } else if hasAccess && !isMonitoring {
            statusMessage = usesInstalledHelper ? "Live frequencies loaded via helper" : "Live frequencies loaded"
        }
    }

    private func ensurePhysicalCoreLayout() {
        if logicalCoreCount <= 0 {
            logicalCoreCount = ProcessInfo.processInfo.processorCount
        }
        if physicalCoreCount <= 0 {
            physicalCoreCount = max(1, (logicalCoreCount + 1) / 2)
        }
        if physicalCores.count != physicalCoreCount {
            physicalCores = (0..<physicalCoreCount).map { physicalID in
                PhysicalCore(id: physicalID, temperatureCelsius: nil, threads: [])
            }
        }
    }

    private func applyFrequencySnapshot(_ snapshot: XCPMSnapshot) {
        var snapshot = snapshot
        cpuBrand = String(cString: xcpm_snapshot_cpu_brand(&snapshot))
        baseMHz = snapshot.base_frequency_mhz
        packageMHz = snapshot.package_frequency_mhz
        maxTurboMHz = snapshot.max_turbo_mhz
        logicalCoreCount = Int(snapshot.core_count)
        physicalCoreCount = max(1, (logicalCoreCount + 1) / 2)
        lastUpdated = Date()
        var threadsByPhysical: [[LogicalThread]] = Array(
            repeating: [],
            count: physicalCoreCount
        )

        for index in 0..<logicalCoreCount {
            let sample = xcpm_snapshot_core(&snapshot, Int32(index))
            let physicalID = index / 2
            let threadIndex = index % 2
            let thread = LogicalThread(
                id: index,
                threadIndex: threadIndex,
                megahertz: sample.frequency_mhz,
                utilization: sample.utilization
            )
            if physicalID < threadsByPhysical.count {
                threadsByPhysical[physicalID].append(thread)
            }
        }

        physicalCores = (0..<physicalCoreCount).map { physicalID in
            let sortedThreads = threadsByPhysical[physicalID].sorted { $0.threadIndex < $1.threadIndex }
            let temp = physicalID < cpuCoreTemps.count ? cpuCoreTemps[physicalID] : nil
            return PhysicalCore(
                id: physicalID,
                temperatureCelsius: temp,
                threads: sortedThreads
            )
        }

    }

    private var cpuCoreTemps: [Double?] = []

    private func recordThrottleHistory() {
        guard packageMHz > 0 else { return }
        let fan0 = fans.first
        let fan1 = fans.count > 1 ? fans[1] : nil
        let sample = ThrottleHistorySample(
            id: (throttleHistory.last?.id ?? -1) + 1,
            recordedAt: Date(),
            packageMHz: packageMHz,
            minCoreMHz: minCoreMHz > 0 ? minCoreMHz : packageMHz,
            peakUtilization: peakThreadUtilization,
            averageUtilization: averageThreadUtilization,
            cpuAverageTempC: cpuAverageTempC,
            cpuProximityTempC: cpuProximityTempC,
            cpuMaxTempC: cpuMaxTempC,
            gpuClockMHz: gpuDiscreteClockMHz,
            gpuUtilization: gpuDiscreteUtilization,
            gpuDiscretePowerW: gpuDiscretePowerW,
            igpuUtilization: gpuIntegratedUtilization,
            igpuPowerW: igpuPowerW,
            systemPowerW: systemPowerW,
            wallPowerW: wallPowerW,
            cpuPackagePowerW: cpuPackagePowerW,
            amdThrottled: gpuThrottled,
            gpuPowerState: gpuPowerState,
            cpuActiveLimits: cpuActiveLimits,
            fan0PctMax: fan0?.percentOfMax,
            fan1PctMax: fan1?.percentOfMax,
            fansAtMax: FanReading.fansAtMax(fans),
            lowPowerMode: SystemContext.lowPowerModeEnabled,
            onAC: systemOnAC,
            performanceState: performanceState
        )
        throttleHistory.append(sample)
        if throttleHistory.count > throttleHistoryCapacity {
            throttleHistory.removeFirst(throttleHistory.count - throttleHistoryCapacity)
        }
    }

    private func recordCalibrationTelemetry() {
        guard isMonitoring, calibrationRecordingEnabled, packageMHz > 0 else { return }
        if let url = CalibrationRecorder.append(from: self) {
            calibrationLogURL = url
        }
    }

    private func applySystemPowerSnapshot() {
        var system = SystemPowerSnapshot()
        guard system_power_read(&system), system.valid else {
            systemPowerW = nil
            wallPowerW = nil
            systemCurrentA = nil
            return
        }

        systemPowerW = system.system_power_w
        wallPowerW = system.wall_estimate_w
        systemCurrentA = system.current_a > 0 ? system.current_a : nil
        systemOnAC = system.on_ac
    }

    private func applyPackagePowerSnapshot(_ power: PackagePowerSnapshot) {
        guard power.valid else {
            packagePowerAvailable = false
            cpuPackagePowerW = nil
            cpuCorePowerW = nil
            igpuPowerW = nil
            dramPowerW = nil
            cpuActiveLimits = ""
            return
        }

        packagePowerAvailable = true
        cpuPackagePowerW = power.package_power_w > 0 ? power.package_power_w : nil
        cpuCorePowerW = power.cpu_power_w > 0 ? power.cpu_power_w : nil
        igpuPowerW = power.gt_power_w > 0 ? power.gt_power_w : nil
        dramPowerW = power.dram_power_w > 0 ? power.dram_power_w : nil

        cpuActiveLimits = withUnsafeBytes(of: power.active_limits) { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: CChar.self).baseAddress else { return "" }
            return String(cString: base)
        }
    }

    private func applyGPUSnapshot() {
        var gpu = GPUPerformanceSnapshot()
        gpuAvailable = gpu_performance_read(&gpu)

        gpuDiscreteClockMHz = gpu_snapshot_discrete_valid(&gpu) ? gpu_snapshot_discrete_core_mhz(&gpu) : nil
        gpuDiscreteUtilization = gpu_snapshot_discrete_valid(&gpu) ? gpu_snapshot_discrete_utilization(&gpu) : nil
        gpuDiscretePowerW = gpu_snapshot_discrete_valid(&gpu) ? gpu_snapshot_discrete_power_w(&gpu) : nil
        if gpu.discrete_max_mhz > 0 {
            gpuDiscreteMaxMHz = gpu.discrete_max_mhz
        }
        gpuIntegratedUtilization = gpu_snapshot_integrated_valid(&gpu) ? gpu_snapshot_integrated_utilization(&gpu) : nil
        gpuThrottled = gpu_snapshot_discrete_throttled(&gpu)
        if gpu_snapshot_discrete_valid(&gpu) {
            gpuDiscreteName = String(cString: gpu_snapshot_discrete_name(&gpu))
        }
        updateGPUPowerState()
    }

    private func updateGPUPowerState() {
        let util = gpuDiscreteUtilization ?? 0
        guard gpuAvailable else {
            gpuPowerState = .unavailable
            return
        }

        if gpuDiscreteClockMHz == nil || gpuDiscreteClockMHz == 0 {
            gpuPowerState = util < 5 ? .asleep : .unavailable
            return
        }

        if let clock = gpuDiscreteClockMHz, util < 8 && clock < 400 {
            gpuPowerState = .idle
        } else if gpuThrottled {
            gpuPowerState = .limited
        } else {
            gpuPowerState = .active
        }
    }

    private func applyThermalSnapshot() {
        var thermal = SMCThermalSnapshot()
        thermalAvailable = smc_thermal_read(&thermal)

        let thermalCoreCount = max(physicalCoreCount, Int(thermal.physical_core_count))
        cpuCoreTemps = (0..<thermalCoreCount).map { index in
            smc_snapshot_cpu_core_valid(&thermal, Int32(index))
                ? smc_snapshot_cpu_core_celsius(&thermal, Int32(index))
                : nil
        }

        cpuAverageTempC = thermal.cpu_average_valid ? thermal.cpu_average_celsius : nil
        cpuProximityTempC = thermal.cpu_proximity_valid ? thermal.cpu_proximity_celsius : nil
        cpuMaxTempC = thermal.cpu_max_valid ? thermal.cpu_max_celsius : nil
        gpuDiscreteTempC = thermal.gpu_discrete_valid ? thermal.gpu_discrete_celsius : nil
        gpuDiscreteName = String(cString: smc_snapshot_gpu_discrete_name(&thermal))
        gpuProximityTempC = thermal.gpu_proximity_valid ? thermal.gpu_proximity_celsius : nil

        let fanCount = max(0, Int(thermal.fan_count))
        fans = (0..<fanCount).map { index in
            FanReading(
                id: index,
                label: String(cString: smc_snapshot_fan_label(&thermal, Int32(index))),
                rpm: smc_snapshot_fan_rpm(&thermal, Int32(index)),
                maxRPM: smc_snapshot_fan_max_rpm(&thermal, Int32(index))
            )
        }

        ensurePhysicalCoreLayout()
        physicalCores = physicalCores.map { core in
            let temp = core.id < cpuCoreTemps.count ? cpuCoreTemps[core.id] : nil
            return PhysicalCore(id: core.id, temperatureCelsius: temp, threads: core.threads)
        }
    }

}