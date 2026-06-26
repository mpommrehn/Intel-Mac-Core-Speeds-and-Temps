import Foundation

enum HelperStressSession {
    @MainActor
    static func run(iterations: Int) async {
        let count = max(1, iterations)
        let uid = getuid()
        var failures = 0
        var lastPackageMHz = 0.0

        print("CPUCoresSpeed helper stress: \(count) snapshot fetches (uid=\(uid))")

        guard PrivilegedSnapshotReader.isRunning(uid: uid) else {
            fputs("Helper is not running. Grant admin access in the app first.\n", stderr)
            exit(1)
        }

        let verify = HelperSignatureVerifier.verifyInstalledMatchesEmbedded()
        if !verify.trusted {
            fputs("Helper trust check failed: \(verify.message)\n", stderr)
            exit(1)
        }

        for index in 0..<count {
            guard let reading = PrivilegedSnapshotReader.readSnapshot(uid: uid) else {
                failures += 1
                if failures <= 3 {
                    fputs("snapshot \(index + 1) failed\n", stderr)
                }
                continue
            }

            lastPackageMHz = reading.snapshot.package_frequency_mhz
            if index == 0 || (index + 1) % 100 == 0 || index == count - 1 {
                print("stress \(index + 1)/\(count) pkg=\(Int(lastPackageMHz)) MHz result=\(reading.result)")
            }
        }

        if failures > 0 {
            fputs("Helper stress finished with \(failures)/\(count) failures\n", stderr)
            exit(1)
        }

        print("Helper stress ok: \(count) fetches, last package=\(Int(lastPackageMHz)) MHz")
    }
}