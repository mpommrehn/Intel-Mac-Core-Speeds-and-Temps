import Foundation

enum PerformanceState: String {
    case normal = "Normal"
    case idleSaving = "Idle Saving"
    case warm = "Warm"
    case throttled = "Throttled"
    case severe = "Severely Throttled"

    var headline: String {
        switch self {
        case .normal: return "Clocks OK"
        case .idleSaving: return "Low Power (Idle)"
        case .warm: return "Clocks Soft-Capped"
        case .throttled: return "CPU Throttled"
        case .severe: return "Severely Throttled"
        }
    }

    var detail: String {
        switch self {
        case .normal:
            return "Package speed matches current CPU demand."
        case .idleSaving:
            return "Clocks are down because load is low. Normal energy saving — not thermal panic."
        case .warm:
            return "Some headroom lost. Watch temps if load rises."
        case .throttled:
            return "Load wants more speed but clocks stayed low. Likely heat or firmware limits."
        case .severe:
            return "Heavy demand with very low clocks — expect typing lag and sluggish UI."
        }
    }

    var isThermalConcern: Bool {
        switch self {
        case .warm, .throttled, .severe: return true
        case .normal, .idleSaving: return false
        }
    }
}

struct PerformanceInputs {
    var baseMHz: Double
    var packageMHz: Double
    var minCoreMHz: Double
    var peakUtil: Double
    var avgUtil: Double
    var cpuMaxTempC: Double?
    var cpuProximityTempC: Double?
    var fansAtMax: Bool
}

enum PerformanceStateClassifier {
    static func classify(_ input: PerformanceInputs) -> PerformanceState {
        guard input.baseMHz > 0, input.packageMHz > 0 else { return .normal }

        let packageRatio = input.packageMHz / input.baseMHz
        let minRatio = input.minCoreMHz > 0 ? input.minCoreMHz / input.baseMHz : packageRatio
        let peakUtil = input.peakUtil
        let avgUtil = input.avgUtil
        let cpuMax = input.cpuMaxTempC ?? 0
        let cpuProx = input.cpuProximityTempC ?? 0
        let hot = cpuMax >= 88 || cpuProx >= 82
        let warmTemp = cpuMax >= 78 || cpuProx >= 74
        let fansMaxed = input.fansAtMax

        let loadLow = peakUtil < 0.18 && avgUtil < 0.12
        let loadModerate = peakUtil < 0.35 && avgUtil < 0.22
        let loadHigh = peakUtil >= 0.35 || avgUtil >= 0.22
        let loadMeaningful = peakUtil >= 0.18 || avgUtil >= 0.12

        if loadLow && packageRatio < 0.95 {
            return .idleSaving
        }

        if loadModerate && packageRatio >= 0.70 {
            return warmTemp ? .warm : .normal
        }

        if loadHigh {
            if packageRatio < 0.55 || minRatio < 0.50 {
                return .severe
            }
            if packageRatio < 0.78 || minRatio < 0.72 {
                return .throttled
            }
        }

        if loadMeaningful && (hot || fansMaxed) && packageRatio < 0.85 {
            return packageRatio < 0.65 ? .severe : .throttled
        }

        if loadMeaningful && packageRatio < 0.72 {
            return .throttled
        }

        if packageRatio < 0.90 && warmTemp && loadMeaningful {
            return .warm
        }

        return .normal
    }
}