import Foundation

/// Append-only calibration CSV for future AI / throttle classification models.
enum CalibrationRecorder {
    static let schemaComment = "# CPUCoresSpeed calibration telemetry schema_version=\(TelemetryCalibrationSample.schemaVersion)"

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("CPUCoresSpeed", isDirectory: true)
            .appendingPathComponent("calibration", isDirectory: true)
    }

    static func dailyFileURL(on date: Date = Date()) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: date)
        return defaultDirectory.appendingPathComponent("telemetry-\(day).csv")
    }

    @discardableResult
    static func ensureDirectory() -> Bool {
        do {
            try FileManager.default.createDirectory(at: defaultDirectory, withIntermediateDirectories: true)
            return true
        } catch {
            return false
        }
    }

    @MainActor
    @discardableResult
    static func append(from viewModel: CoreFrequencyViewModel, to url: URL? = nil) -> URL? {
        let target = url ?? dailyFileURL()
        guard ensureDirectory() else { return nil }

        let fileExists = FileManager.default.fileExists(atPath: target.path)
        let row = TelemetryCalibrationSample.csvRow(from: viewModel) + "\n"

        do {
            if !fileExists {
                let preamble = schemaComment + "\n" + TelemetryCalibrationSample.csvHeader + "\n"
                try preamble.write(to: target, atomically: true, encoding: .utf8)
            }
            let handle = try FileHandle(forWritingTo: target)
            defer { try? handle.close() }
            try handle.seekToEnd()
            if let data = row.data(using: .utf8) {
                try handle.write(contentsOf: data)
            }
            return target
        } catch {
            return nil
        }
    }

    @MainActor
    static func exportSparklineHistory(from viewModel: CoreFrequencyViewModel, to path: String) throws {
        let url = URL(fileURLWithPath: path)
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var csv = schemaComment + "\n" + TelemetryCalibrationSample.csvHeader + "\n"
        for sample in viewModel.throttleHistory {
            let row = TelemetryCalibrationSample.csvRow(
                from: sample,
                baseMHz: viewModel.baseMHz,
                maxTurboMHz: viewModel.maxTurboMHz,
                gpuMaxMHz: viewModel.gpuDiscreteMaxMHz,
                sessionID: viewModel.calibrationSessionID
            )
            csv.append(row + "\n")
        }
        try csv.write(to: url, atomically: true, encoding: .utf8)
    }
}