// A defaults domain for one test. Removing a domain leaves its empty plist, which
// `defaults domains` still lists, so the release deletes the file too.

public import Foundation

public final class ScratchDefaults: UserDefaults {
    private let domain: String

    public init?(prefix: String = "OpenSkyTestDefaults") {
        domain = "\(prefix)-\(UUID().uuidString)"
        super.init(suiteName: domain)
    }

    deinit {
        removePersistentDomain(forName: domain)
        let file = URL.libraryDirectory.appending(path: "Preferences/\(domain).plist")
        try? FileManager.default.removeItem(at: file)
    }
}
