@testable import CPUCoresSpeedCore
import XCTest

final class HelperSecurityTests: XCTestCase {
    func testGpuSwitchParserHandlesEmptyInput() {
        let parsed = SystemPolicyParser.parsePmsetCustomOutput("")
        XCTAssertNil(parsed.ac)
        XCTAssertNil(parsed.battery)
    }

    func testTelemetrySchemaIncludesSessionAndPolicyColumns() {
        XCTAssertTrue(TelemetrySchema.csvHeader.contains("session_id"))
        XCTAssertTrue(TelemetrySchema.csvHeader.contains("gpu_switch_ac"))
        XCTAssertTrue(TelemetrySchema.csvHeader.contains("label_gpu_heat_limited"))
    }
}