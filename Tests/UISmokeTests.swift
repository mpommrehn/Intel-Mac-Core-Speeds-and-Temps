@testable import CPUCoresSpeedCore
import XCTest

final class UISmokeTests: XCTestCase {
    func testAdminPromptWhenNoAccess() {
        XCTAssertTrue(UISnapshotLogic.showsAdminPrompt(hasAccess: false))
        XCTAssertFalse(UISnapshotLogic.showsAdminPrompt(hasAccess: true))
    }

    func testIgpuSparklineOnIntel() {
        XCTAssertTrue(UISnapshotLogic.showsIgpuSparkline(isIntel: true, historyHasIgpu: false))
        XCTAssertTrue(UISnapshotLogic.showsIgpuSparkline(isIntel: false, historyHasIgpu: true))
        XCTAssertFalse(UISnapshotLogic.showsIgpuSparkline(isIntel: false, historyHasIgpu: false))
    }

    func testSparklineReadyThreshold() {
        XCTAssertFalse(UISnapshotLogic.sparklineReady(sampleCount: 0))
        XCTAssertFalse(UISnapshotLogic.sparklineReady(sampleCount: 1))
        XCTAssertTrue(UISnapshotLogic.sparklineReady(sampleCount: 2))
    }

    func testPerformanceBannerThermalOnly() {
        XCTAssertTrue(UISnapshotLogic.performanceBannerVisible(state: .throttled, hasAccess: true))
        XCTAssertFalse(UISnapshotLogic.performanceBannerVisible(state: .idleSaving, hasAccess: true))
        XCTAssertFalse(UISnapshotLogic.performanceBannerVisible(state: .throttled, hasAccess: false))
    }

    func testPerformanceStateHeadlinesNonEmpty() {
        for state in [PerformanceState.normal, .idleSaving, .warm, .throttled, .severe] {
            XCTAssertFalse(state.headline.isEmpty)
            XCTAssertFalse(state.detail.isEmpty)
        }
    }
}