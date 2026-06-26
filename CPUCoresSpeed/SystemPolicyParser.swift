import Foundation

enum SystemPolicyParser {
    static func parsePmsetCustomOutput(_ text: String) -> (ac: Int?, battery: Int?) {
        var section: String?
        var ac: Int?
        var battery: Int?

        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "AC Power:" {
                section = "ac"
                continue
            }
            if trimmed == "Battery Power:" {
                section = "battery"
                continue
            }
            guard trimmed.hasPrefix("gpuswitch") else { continue }

            let parts = trimmed.split(whereSeparator: \.isWhitespace)
            guard let raw = parts.last, let value = Int(raw) else { continue }

            switch section {
            case "ac": ac = value
            case "battery": battery = value
            default: break
            }
        }

        return (ac, battery)
    }

    static func gpuSwitchLabel(_ value: Int?) -> String {
        switch value {
        case 0: return "integrated_only"
        case 1: return "discrete_only"
        case 2: return "automatic"
        default: return ""
        }
    }
}