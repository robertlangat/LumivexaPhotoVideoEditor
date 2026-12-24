import Foundation

/// Values the owner fills in before release.
enum AppInfo {
    /// Where "Contact support" writes to. Replace with an inbox you own.
    static let supportEmail = "support@lumivexa.com"
    /// Numeric App Store ID, available once the app record exists in App Store Connect.
    static let appStoreID = ""
    static let slogan = "Capture. Enhance. Shine."
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0" }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1" }
    static var storeURL: URL? { appStoreID.isEmpty ? nil : URL(string: "https://apps.apple.com/app/id\(appStoreID)") }

    /// Switches used by automated tests. Compiled out of release builds.
    enum Launch {
        #if DEBUG
        static let arguments = ProcessInfo.processInfo.arguments
        #else
        static let arguments: [String] = []
        #endif
        static var isTesting: Bool { arguments.contains("-uitest") }
        static var freshInstall: Bool { arguments.contains("-fresh") }
    }
}
