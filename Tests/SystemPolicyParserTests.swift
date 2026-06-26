@testable import CPUCoresSpeedCore
import XCTest

final class SystemPolicyParserTests: XCTestCase {
    func testParsePmsetCustomOutput() {
        let sample = """
        AC Power:
         gpuswitch            2
         sleep                1
        Battery Power:
         gpuswitch            1
         sleep                28
        """

        let parsed = SystemPolicyParser.parsePmsetCustomOutput(sample)
        XCTAssertEqual(parsed.ac, 2)
        XCTAssertEqual(parsed.battery, 1)
    }

    func testParsePmsetIgnoresUnknownSections() {
        let sample = """
        gpuswitch            9
        AC Power:
         gpuswitch            0
        """

        let parsed = SystemPolicyParser.parsePmsetCustomOutput(sample)
        XCTAssertEqual(parsed.ac, 0)
        XCTAssertNil(parsed.battery)
    }

    func testGpuSwitchLabels() {
        XCTAssertEqual(SystemPolicyParser.gpuSwitchLabel(0), "integrated_only")
        XCTAssertEqual(SystemPolicyParser.gpuSwitchLabel(1), "discrete_only")
        XCTAssertEqual(SystemPolicyParser.gpuSwitchLabel(2), "automatic")
        XCTAssertEqual(SystemPolicyParser.gpuSwitchLabel(nil), "")
        XCTAssertEqual(SystemPolicyParser.gpuSwitchLabel(99), "")
    }
}