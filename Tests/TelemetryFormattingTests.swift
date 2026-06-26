@testable import CPUCoresSpeedCore
import XCTest

final class TelemetryFormattingTests: XCTestCase {
    func testCsvEscapePlainText() {
        XCTAssertEqual(TelemetryFormatting.csvEscape("Normal"), "Normal")
    }

    func testCsvEscapeQuotesAndCommas() {
        XCTAssertEqual(TelemetryFormatting.csvEscape("a,b"), "\"a,b\"")
        XCTAssertEqual(TelemetryFormatting.csvEscape("say \"hi\""), "\"say \"\"hi\"\"\"")
    }

    func testFormatBool() {
        XCTAssertEqual(TelemetryFormatting.formatBool(true), "1")
        XCTAssertEqual(TelemetryFormatting.formatBool(false), "0")
        XCTAssertEqual(TelemetryFormatting.formatBoolOptional(nil), "")
    }

    func testFormatDouble() {
        XCTAssertEqual(TelemetryFormatting.formatDouble(12.5), "12.50")
        XCTAssertEqual(TelemetryFormatting.formatDouble(nil), "")
    }

    func testCalibrationHeaderColumnCount() {
        let columns = TelemetryFormatting.columnCount(in: TelemetrySchema.csvHeader)
        XCTAssertEqual(columns, 50)
        XCTAssertTrue(TelemetrySchema.csvHeader.contains("label_gpu_heat_limited"))
        XCTAssertEqual(TelemetrySchema.version, 2)
    }

    func testJoinFields() {
        XCTAssertEqual(TelemetryFormatting.joinFields(["a", "b", "c"]), "a,b,c")
    }
}