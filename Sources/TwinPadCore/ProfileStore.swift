import Foundation

public struct ProfileLoadResult: Sendable, Equatable {
    public let profile: ControllerProfile
    public let warning: String?
    public let recoveredFromCorruption: Bool

    public init(profile: ControllerProfile, warning: String? = nil, recoveredFromCorruption: Bool = false) {
        self.profile = profile
        self.warning = warning
        self.recoveredFromCorruption = recoveredFromCorruption
    }
}

public final class ProfileStore: Sendable {
    public static let fileName = "profiles.json"

    public let baseURL: URL
    public var fileURL: URL {
        baseURL.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    public init(baseURL: URL? = nil) {
        if let baseURL {
            self.baseURL = baseURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.baseURL = appSupport.appendingPathComponent("TwinPad", isDirectory: true)
        }
    }

    public func load() -> ProfileLoadResult {
        let fm = FileManager.default
        let url = fileURL

        guard fm.fileExists(atPath: url.path) else {
            return ProfileLoadResult(profile: DefaultProfiles.standard())
        }

        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            var profile = try decoder.decode(ControllerProfile.self, from: data)
            sanitize(&profile)
            return ProfileLoadResult(profile: profile)
        } catch {
            // Preserve the corrupt file with a timestamped backup and recover cleanly.
            let backupName = "profiles.corrupt-\(Self.backupTimestamp()).json"
            let backupURL = baseURL.appendingPathComponent(backupName, isDirectory: false)
            try? fm.moveItem(at: url, to: backupURL)
            return ProfileLoadResult(
                profile: DefaultProfiles.standard(),
                warning: "Corrupt profile recovered to defaults (backup saved as \(backupName))",
                recoveredFromCorruption: true
            )
        }
    }

    public func save(_ profile: ControllerProfile) throws {
        var sanitized = profile
        sanitize(&sanitized)

        let fm = FileManager.default
        try fm.createDirectory(at: baseURL, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(sanitized)
        try data.write(to: fileURL, options: [.atomic])
    }

    private func sanitize(_ profile: inout ControllerProfile) {
        if !profile.stickSettings.deadzone.isFinite {
            profile.stickSettings.deadzone = 0.15
        } else {
            profile.stickSettings.deadzone = min(max(profile.stickSettings.deadzone, 0.0), 0.90)
        }
        if profile.webSocketPort == 0 {
            profile.webSocketPort = DefaultProfiles.defaultWebSocketPort
        }
        profile.buttonMap = profile.buttonMap.filter { (0...14).contains($0.key) }
    }

    private static func backupTimestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate]
        return formatter.string(from: Date()).replacingOccurrences(of: ":", with: "")
    }
}
