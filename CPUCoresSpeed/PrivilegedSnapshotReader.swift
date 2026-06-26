import Foundation

enum PrivilegedSnapshotReader {
    static var installedHelperPath: String {
        PrivilegedHelperInstaller.installedHelperPath
    }

    static var installLogPath: String {
        PrivilegedHelperInstaller.installLogPath
    }

    static func isInstalled() -> Bool {
        PrivilegedHelperInstaller.isInstalled()
    }

    static func isRunning(uid: uid_t = getuid()) -> Bool {
        xcpm_helper_is_running(uid)
    }

    static func readSnapshot(uid: uid_t = getuid()) -> (snapshot: XCPMSnapshot, result: Int32, packagePower: PackagePowerSnapshot)? {
        guard isRunning(uid: uid) else { return nil }

        if PrivilegedHelperInstaller.isInstalled() {
            let verify = HelperSignatureVerifier.verifyInstalledMatchesEmbedded()
            guard verify.trusted else { return nil }
        }

        var snapshot = XCPMSnapshot()
        var result: Int32 = 0
        var packagePower = PackagePowerSnapshot()
        let status = xcpm_helper_fetch_snapshot(uid, &snapshot, &result, &packagePower)
        guard status == 0 else { return nil }
        return (snapshot, result, packagePower)
    }

    static func requestShutdown(uid: uid_t = getuid()) {
        guard isRunning(uid: uid) else { return }
        _ = xcpm_helper_request_shutdown(uid)
    }
}