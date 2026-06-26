@testable import CPUCoresSpeedCore
import XCTest

final class PerformanceStateClassifierTests: XCTestCase {
    private let baseMHz = 2400.0

    func testIdleSavingLowLoadLowClocks() {
        let state = classify(
            packageMHz: 1200,
            minCoreMHz: 1200,
            peakUtil: 0.05,
            avgUtil: 0.04
        )
        XCTAssertEqual(state, .idleSaving)
        XCTAssertFalse(state.isThermalConcern)
    }

    func testNormalModerateLoadHealthyClocks() {
        let state = classify(
            packageMHz: 2000,
            minCoreMHz: 1900,
            peakUtil: 0.25,
            avgUtil: 0.15
        )
        XCTAssertEqual(state, .normal)
    }

    func testSevereHighLoadVeryLowClocks() {
        let state = classify(
            packageMHz: 1100,
            minCoreMHz: 1000,
            peakUtil: 0.80,
            avgUtil: 0.50
        )
        XCTAssertEqual(state, .severe)
        XCTAssertTrue(state.isThermalConcern)
    }

    func testThrottledHighLoadDepressedClocks() {
        let state = classify(
            packageMHz: 1600,
            minCoreMHz: 1500,
            peakUtil: 0.60,
            avgUtil: 0.35
        )
        XCTAssertEqual(state, .throttled)
        XCTAssertTrue(state.isThermalConcern)
    }

    func testWarmModerateLoadWithHotTemps() {
        let state = classify(
            packageMHz: 1900,
            minCoreMHz: 1850,
            peakUtil: 0.25,
            avgUtil: 0.15,
            cpuMaxTempC: 80,
            cpuProximityTempC: 75
        )
        XCTAssertEqual(state, .warm)
    }

    func testThermalThrottleWithMaxFans() {
        let state = classify(
            packageMHz: 1500,
            minCoreMHz: 1400,
            peakUtil: 0.40,
            avgUtil: 0.20,
            fansAtMax: true
        )
        XCTAssertEqual(state, .throttled)
    }

    func testZeroBaseReturnsNormal() {
        let input = PerformanceInputs(
            baseMHz: 0,
            packageMHz: 1000,
            minCoreMHz: 900,
            peakUtil: 0.5,
            avgUtil: 0.3,
            cpuMaxTempC: nil,
            cpuProximityTempC: nil,
            fansAtMax: false
        )
        XCTAssertEqual(PerformanceStateClassifier.classify(input), .normal)
    }

    private func classify(
        packageMHz: Double,
        minCoreMHz: Double,
        peakUtil: Double,
        avgUtil: Double,
        cpuMaxTempC: Double? = nil,
        cpuProximityTempC: Double? = nil,
        fansAtMax: Bool = false
    ) -> PerformanceState {
        let input = PerformanceInputs(
            baseMHz: baseMHz,
            packageMHz: packageMHz,
            minCoreMHz: minCoreMHz,
            peakUtil: peakUtil,
            avgUtil: avgUtil,
            cpuMaxTempC: cpuMaxTempC,
            cpuProximityTempC: cpuProximityTempC,
            fansAtMax: fansAtMax
        )
        return PerformanceStateClassifier.classify(input)
    }
}