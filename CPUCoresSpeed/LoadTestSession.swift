import Foundation

enum LoadTestSession {
    @MainActor
    static func run(seconds: Int, outputPath: String) async {
        let viewModel = CoreFrequencyViewModel()
        let interval = 0.5
        let samples = max(1, Int(Double(seconds) / interval))
        let url = URL(fileURLWithPath: outputPath)

        var csv = CalibrationRecorder.schemaComment + "\n" + TelemetryCalibrationSample.csvHeader + "\n"

        print("CPUCoresSpeed load test: \(seconds)s, \(samples) samples -> \(outputPath)")
        print("Raise load now (browser tabs, apps). Press Ctrl+C to stop early.")

        viewModel.isMonitoring = true

        for index in 0..<samples {
            viewModel.refresh()
            csv.append(TelemetryCalibrationSample.csvRow(from: viewModel) + "\n")

            if index == 0 || (index + 1) % 20 == 0 || index == samples - 1 {
                print("sample \(index + 1)/\(samples) pkg=\(Int(viewModel.packageMHz)) peak=\(Int(viewModel.peakThreadUtilization * 100))% state=\(viewModel.performanceState.rawValue)")
            }

            if index < samples - 1 {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }

        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            print("Wrote \(samples) calibration samples to \(outputPath)")
        } catch {
            fputs("Failed to write load test CSV: \(error)\n", stderr)
        }

        viewModel.shutdownHelper()
    }

    @MainActor
    static func recordCalibration(seconds: Int, outputPath: String?) async {
        let viewModel = CoreFrequencyViewModel()
        let interval = 0.5
        let samples = max(1, Int(Double(seconds) / interval))
        let url = outputPath.map { URL(fileURLWithPath: $0) }

        print("CPUCoresSpeed calibration capture: \(seconds)s, \(samples) samples")
        if let url {
            print("Output: \(url.path)")
        } else {
            print("Output: \(CalibrationRecorder.dailyFileURL().path) (append)")
        }

        viewModel.calibrationRecordingEnabled = true
        viewModel.isMonitoring = true

        for index in 0..<samples {
            viewModel.refresh()
            if let url {
                _ = CalibrationRecorder.append(from: viewModel, to: url)
            }

            if index == 0 || (index + 1) % 20 == 0 || index == samples - 1 {
                print("sample \(index + 1)/\(samples) state=\(viewModel.performanceState.rawValue) igpu=\(Int(viewModel.gpuIntegratedUtilization ?? 0))%")
            }

            if index < samples - 1 {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }

        viewModel.shutdownHelper()
        print("Calibration capture complete.")
    }
}