import Foundation
import Security
import ServiceManagement

enum PrivilegedHelperInstaller {
    /// SMJobBless label (bundle id) — separate from the on-disk helper name.
    static let helperLabel = "com.markpommrehn.CPUCoresSpeedHelper"
    /// Short installed binary name (matches helper process name limits).
    static let installedHelperPath = "/Library/PrivilegedHelperTools/CPUCoresSpeedHelper"
    static let installLogPath = "/tmp/CPUCoresSpeed-helper.log"

    enum InstallOutcome: Equatable {
        case success(method: String)
        case cancelled
        case failed(String)
    }

    static func isInstalled() -> Bool {
        FileManager.default.isExecutableFile(atPath: installedHelperPath)
    }

    /// One admin prompt for local/ad-hoc builds; SMJobBless only when the app has a real team signature.
    static func install(uid: uid_t = getuid()) -> InstallOutcome {
        if HelperSignatureVerifier.appHasDeveloperTeamSignature() {
            switch smJobBlessInstall(uid: uid) {
            case .success(let method):
                return .success(method: method)
            case .cancelled:
                return .cancelled
            case .failed:
                break
            }
        }

        return legacyInstall(uid: uid)
    }

    static func uninstall(uid: uid_t = getuid()) {
        removeLegacyArtifacts(uid: uid)
    }

    private static func smJobBlessInstall(uid: uid_t) -> InstallOutcome {
        guard HelperSignatureVerifier.embeddedHelperURL() != nil else {
            return .failed("Embedded helper not found")
        }

        var authRef: AuthorizationRef?
        guard AuthorizationCreate(nil, nil, [], &authRef) == errAuthorizationSuccess,
              let authRef else {
            return .failed("Unable to create AuthorizationRef")
        }

        var cfError: Unmanaged<CFError>?
        let blessed = SMJobBless(
            kSMDomainSystemLaunchd,
            helperLabel as CFString,
            authRef,
            &cfError
        )

        guard blessed else {
            if let cfError {
                let description = (cfError.takeRetainedValue() as Error).localizedDescription
                return .failed("SMJobBless failed: \(description)")
            }
            return .failed("SMJobBless failed")
        }

        stopExisting(uid: uid)

        switch launchInstalledHelper(uid: uid) {
        case .success:
            let verify = HelperSignatureVerifier.verifyInstalledMatchesEmbedded()
            if verify.trusted {
                return .success(method: "SMJobBless")
            }
            return .failed(verify.message)
        case .cancelled:
            return .cancelled
        case .failed(let message):
            return .failed(message)
        }
    }

    private static func legacyInstall(uid: uid_t) -> InstallOutcome {
        guard let embedded = HelperSignatureVerifier.embeddedHelperURL()?.path else {
            return .failed("Embedded helper not found in app bundle")
        }

        stopExisting(uid: uid)

        let socketPath = "/tmp/CPUCoresSpeed.\(uid).sock"
        let pidPath = "/tmp/CPUCoresSpeed.\(uid).pid"

        let blessedPath = "/Library/PrivilegedHelperTools/\(helperLabel)"
        let steps = [
            "killall CPUCoresSpeedHelper 2>/dev/null || true",
            "killall \(helperLabel) 2>/dev/null || true",
            "rm -f \(shellEscape(blessedPath))",
            "mkdir -p /Library/PrivilegedHelperTools",
            "cp \(shellEscape(embedded)) \(shellEscape(installedHelperPath))",
            "chown root:wheel \(shellEscape(installedHelperPath))",
            "chmod 755 \(shellEscape(installedHelperPath))",
            "xattr -dr com.apple.quarantine \(shellEscape(installedHelperPath)) 2>/dev/null || true",
            "rm -f \(shellEscape(installLogPath)) \(shellEscape(socketPath)) \(shellEscape(pidPath))",
            "\(shellEscape(installedHelperPath)) --launch-daemon --uid \(uid)",
            "test -S \(shellEscape(socketPath))",
        ]

        switch runPrivilegedShell(steps.joined(separator: " && ")) {
        case .success:
            break
        case .cancelled:
            return .cancelled
        case .failed(let message):
            return .failed(message)
        }

        guard PrivilegedSnapshotReader.isRunning(uid: uid) else {
            return .failed("Helper did not start. Check \(installLogPath)")
        }

        let verify = HelperSignatureVerifier.verifyInstalledMatchesEmbedded()
        if !verify.trusted {
            return .failed(verify.message)
        }

        return .success(method: "admin-install")
    }

    private static func launchInstalledHelper(uid: uid_t) -> InstallOutcome {
        let socketPath = "/tmp/CPUCoresSpeed.\(uid).sock"
        let pidPath = "/tmp/CPUCoresSpeed.\(uid).pid"
        let steps = [
            "killall CPUCoresSpeedHelper 2>/dev/null || true",
            "rm -f \(shellEscape(socketPath)) \(shellEscape(pidPath))",
            "\(shellEscape(installedHelperPath)) --launch-daemon --uid \(uid)",
            "test -S \(shellEscape(socketPath))",
        ]

        switch runPrivilegedShell(steps.joined(separator: " && ")) {
        case .success:
            return PrivilegedSnapshotReader.isRunning(uid: uid)
                ? .success(method: "SMJobBless")
                : .failed("Blessed helper did not start")
        case .cancelled:
            return .cancelled
        case .failed(let message):
            return .failed(message)
        }
    }

    private static func stopExisting(uid: uid_t) {
        xcpm_helper_stop_existing(uid)
        PrivilegedSnapshotReader.requestShutdown(uid: uid)
    }

    private static func removeLegacyArtifacts(uid: uid_t) {
        xcpm_helper_stop_existing(uid)
        let paths = [
            installedHelperPath,
            "/Library/PrivilegedHelperTools/\(helperLabel)",
            installLogPath,
            "/tmp/CPUCoresSpeed.\(uid).sock",
            "/tmp/CPUCoresSpeed.\(uid).pid",
        ]
        for path in paths {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    private enum ShellOutcome {
        case success
        case cancelled
        case failed(String)
    }

    private static func runPrivilegedShell(_ command: String) -> ShellOutcome {
        let oneLine = command
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\", with: " ")
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let escaped = oneLine
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"

        var error: NSDictionary?
        guard let appleScript = NSAppleScript(source: script) else {
            return .failed("Failed to create authorization script")
        }

        _ = appleScript.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? -1
            let message = (error[NSAppleScript.errorMessage] as? String) ?? "Unknown authorization error"
            if code == -128 {
                return .cancelled
            }
            return .failed(message)
        }
        return .success
    }

    private static func shellEscape(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}