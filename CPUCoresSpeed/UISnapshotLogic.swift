import Foundation

/// Testable UI state helpers (admin prompt, sparkline panels).
enum UISnapshotLogic {
    static func showsAdminPrompt(hasAccess: Bool) -> Bool {
        !hasAccess
    }

    static func showsIgpuSparkline(isIntel: Bool, historyHasIgpu: Bool) -> Bool {
        isIntel || historyHasIgpu
    }

    static func showsGpuSparkline(historyHasDiscreteClock: Bool) -> Bool {
        historyHasDiscreteClock
    }

    static func sparklineReady(sampleCount: Int) -> Bool {
        sampleCount >= 2
    }

    static func performanceBannerVisible(state: PerformanceState, hasAccess: Bool) -> Bool {
        hasAccess && state.isThermalConcern
    }
}