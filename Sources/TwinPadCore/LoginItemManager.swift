import Darwin
import Foundation
import ServiceManagement

public enum LaunchAtLoginStatus: Sendable, Equatable {
    case enabledViaSMAppService
    case requiresApproval
    case enabledViaLaunchAgent
    case disabled
    case error(String)

    public var displayText: String {
        switch self {
        case .enabledViaSMAppService:
            return "Enabled (App Service)"
        case .requiresApproval:
            return "Approval Needed in Login Items"
        case .enabledViaLaunchAgent:
            return "Enabled (Background LaunchAgent)"
        case .disabled:
            return "Disabled"
        case .error(let message):
            return "Error: \(message)"
        }
    }

    public var isEnabled: Bool {
        switch self {
        case .enabledViaSMAppService, .requiresApproval, .enabledViaLaunchAgent:
            return true
        case .disabled, .error:
            return false
        }
    }
}

public final class LoginItemManager: Sendable {
    public static let bundleIdentifier = "com.local.twinpad"
    public static let launchAgentLabel = "com.local.twinpad"
    public static let installedAppPath = "/Applications/TwinPad.app"
    public static let installedExecutablePath = "/Applications/TwinPad.app/Contents/MacOS/TwinPad"

    public let plistURL: URL
    public let logsDirectoryURL: URL

    public init(plistURL: URL? = nil, logsDirectoryURL: URL? = nil) {
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        self.plistURL = plistURL
            ?? homeURL.appendingPathComponent("Library/LaunchAgents/\(Self.launchAgentLabel).plist", isDirectory: false)
        self.logsDirectoryURL = logsDirectoryURL
            ?? homeURL.appendingPathComponent("Library/Logs/TwinPad", isDirectory: true)
    }

    public static func makeLaunchAgentPlist(
        executablePath: String = installedExecutablePath,
        logsDirectoryPath: String? = nil
    ) -> [String: Any] {
        let resolvedLogsDir = logsDirectoryPath
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Logs/TwinPad", isDirectory: true).path
        return [
            "Label": launchAgentLabel,
            "ProgramArguments": [executablePath, "--background"],
            "RunAtLoad": true,
            "KeepAlive": false,
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive",
            "AssociatedBundleIdentifiers": [bundleIdentifier],
            "StandardOutPath": "\(resolvedLogsDir)/twinpad.out.log",
            "StandardErrorPath": "\(resolvedLogsDir)/twinpad.err.log"
        ]
    }

    public static func makeLaunchAgentPlistData(
        executablePath: String = installedExecutablePath,
        logsDirectoryPath: String? = nil
    ) throws -> Data {
        let plist = makeLaunchAgentPlist(executablePath: executablePath, logsDirectoryPath: logsDirectoryPath)
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    public func hasLaunchAgentPlist() -> Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    public func writeLaunchAgentPlist(executablePath: String = installedExecutablePath) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: logsDirectoryURL, withIntermediateDirectories: true)
        let data = try Self.makeLaunchAgentPlistData(
            executablePath: executablePath,
            logsDirectoryPath: logsDirectoryURL.path
        )
        try data.write(to: plistURL, options: [.atomic])
    }

    public func removeLaunchAgentPlist() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: plistURL.path) {
            try fm.removeItem(at: plistURL)
        }
    }

    public func currentStatus(checkSMAppService: Bool = true) -> LaunchAtLoginStatus {
        if checkSMAppService {
            let smStatus = SMAppService.mainApp.status
            switch smStatus {
            case .requiresApproval:
                return .requiresApproval
            case .enabled:
                return .enabledViaSMAppService
            default:
                break
            }
        }
        return hasLaunchAgentPlist() ? .enabledViaLaunchAgent : .disabled
    }

    public func enable(
        preferredExecutablePath: String? = nil,
        runLaunchctl: Bool = true
    ) -> LaunchAtLoginStatus {
        let fm = FileManager.default
        let executablePath: String
        if let preferredExecutablePath, fm.fileExists(atPath: preferredExecutablePath) {
            executablePath = preferredExecutablePath
        } else if fm.fileExists(atPath: Self.installedExecutablePath) {
            executablePath = Self.installedExecutablePath
        } else if let currentExecutable = Bundle.main.executableURL?.path, fm.fileExists(atPath: currentExecutable) {
            executablePath = currentExecutable
        } else {
            executablePath = preferredExecutablePath ?? Self.installedExecutablePath
        }

        if runLaunchctl {
            let smStatus = SMAppService.mainApp.status
            if smStatus == .enabled || smStatus == .requiresApproval {
                try? SMAppService.mainApp.unregister()
            }
        }

        do {
            try writeLaunchAgentPlist(executablePath: executablePath)
        } catch {
            return .error("Failed to write LaunchAgent: \(error.localizedDescription)")
        }

        if runLaunchctl {
            let domain = "gui/\(getuid())"
            let serviceTarget = "\(domain)/\(Self.launchAgentLabel)"
            let printResult = runCommand("/bin/launchctl", arguments: ["print", serviceTarget])

            // Avoid calling bootout/bootstrap on our own active launchd job, which would terminate this process.
            let isLoaded = printResult.exitCode == 0
            if !isLoaded {
                let bootstrapResult = runCommand("/bin/launchctl", arguments: ["bootstrap", domain, plistURL.path])
                if bootstrapResult.exitCode != 0 {
                    let detail = bootstrapResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    return .error(detail.isEmpty ? "launchctl bootstrap exited \(bootstrapResult.exitCode)" : detail)
                }
            }
        }

        return currentStatus(checkSMAppService: runLaunchctl)
    }

    public func disable(runLaunchctl: Bool = true) -> LaunchAtLoginStatus {
        if runLaunchctl {
            let smStatus = SMAppService.mainApp.status
            if smStatus == .enabled || smStatus == .requiresApproval {
                try? SMAppService.mainApp.unregister()
            }

            let domain = "gui/\(getuid())"
            let serviceTarget = "\(domain)/\(Self.launchAgentLabel)"
            let printResult = runCommand("/bin/launchctl", arguments: ["print", serviceTarget])
            if printResult.exitCode == 0 && !Self.outputContainsCurrentPID(printResult.stdout) {
                _ = runCommand("/bin/launchctl", arguments: ["bootout", serviceTarget])
            }
        }

        do {
            try removeLaunchAgentPlist()
        } catch {
            return .error("Failed to remove LaunchAgent: \(error.localizedDescription)")
        }

        return currentStatus(checkSMAppService: runLaunchctl)
    }

    public func registerSMAppService() -> LaunchAtLoginStatus {
        do {
            try SMAppService.mainApp.register()
            return currentStatus(checkSMAppService: true)
        } catch {
            return .error(error.localizedDescription)
        }
    }

    public func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static func outputContainsCurrentPID(_ output: String) -> Bool {
        let needle = "pid = \(getpid())"
        return output.contains(needle)
    }

    private func runCommand(_ executablePath: String, arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        return (
            process.terminationStatus,
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }
}
