import CryptoKit
import Foundation
import Security

enum HelperSignatureVerifier {
    static let helperLabel = PrivilegedHelperInstaller.helperLabel

    struct VerificationResult: Equatable {
        let trusted: Bool
        let message: String
    }

    static func embeddedHelperURL() -> URL? {
        let bundle = Bundle.main.bundleURL
        let blessed = bundle
            .appendingPathComponent("Contents/Library/LaunchServices/\(helperLabel)/\(helperLabel)")
        if blessed.isExecutableFile {
            return blessed
        }

        let macos = bundle.appendingPathComponent("Contents/MacOS/CPUCoresSpeedHelper")
        if macos.isExecutableFile {
            return macos
        }
        return nil
    }

    static func installedHelperURL() -> URL? {
        let path = PrivilegedHelperInstaller.installedHelperPath
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    static func verifyInstalledMatchesEmbedded() -> VerificationResult {
        guard let embedded = embeddedHelperURL() else {
            return VerificationResult(trusted: false, message: "Embedded helper not found in app bundle")
        }

        guard let installed = installedHelperURL() else {
            return VerificationResult(trusted: false, message: "Installed helper is missing")
        }

        guard let embeddedHash = fileSHA256(for: embedded),
              let installedHash = fileSHA256(for: installed) else {
            return VerificationResult(trusted: false, message: "Unable to hash helper binaries")
        }

        if embeddedHash == installedHash {
            return VerificationResult(trusted: true, message: "Installed helper matches embedded binary")
        }

        return VerificationResult(
            trusted: false,
            message: "Installed helper does not match embedded copy — tap Grant Admin Access again"
        )
    }

    static func appHasDeveloperTeamSignature() -> Bool {
        guard let teamID = signingTeamIdentifier(for: Bundle.main.bundleURL), !teamID.isEmpty else {
            return false
        }
        return teamID != "(null)"
    }

    private static func fileSHA256(for url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk: Data
            if #available(macOS 10.15.4, *) {
                guard let data = try? handle.read(upToCount: 1 << 20), !data.isEmpty else { break }
                chunk = data
            } else {
                break
            }
            hasher.update(data: chunk)
        }

        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func signingTeamIdentifier(for url: URL) -> String? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else {
            return nil
        }

        var information: CFDictionary?
        guard SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: UInt32(kSecCSDynamicInformation)),
            &information
        ) == errSecSuccess,
              let information else {
            return nil
        }

        return (information as NSDictionary)[kSecCodeInfoTeamIdentifier] as? String
    }
}

private extension URL {
    var isExecutableFile: Bool {
        FileManager.default.isExecutableFile(atPath: path)
    }
}