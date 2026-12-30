import Foundation

public enum ServerState: String, Codable, Sendable {
    case stopped
    case starting
    case running
    case shell
    case stopping
    case error
}

public enum WorkspaceLayout: String, Codable, CaseIterable, Sendable {
    case grid2x2 = "grid-2x2"
    case gridAuto = "grid-auto"
    case tabs = "tabs"
}

public struct QuickSnippet: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var command: String
    public var sendEnter: Bool?

    public init(id: String, label: String, command: String, sendEnter: Bool? = true) {
        self.id = id
        self.label = label
        self.command = command
        self.sendEnter = sendEnter
    }
}

public struct ServerConfig: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var cwd: String
    public var command: String
    public var shell: String?
    public var env: [String: String]?
    public var autoStart: Bool?
    public var autoRestartOnCrash: Bool?
    public var notifyOnCrash: Bool?
    public var startupDelayMs: Int?
    public var color: String?
    public var snippets: [QuickSnippet]?

    public init(
        id: String,
        name: String,
        cwd: String,
        command: String,
        shell: String? = nil,
        env: [String: String]? = nil,
        autoStart: Bool? = nil,
        autoRestartOnCrash: Bool? = nil,
        notifyOnCrash: Bool? = nil,
        startupDelayMs: Int? = nil,
        color: String? = nil,
        snippets: [QuickSnippet]? = nil
    ) {
        self.id = id
        self.name = name
        self.cwd = cwd
        self.command = command
        self.shell = shell
        self.env = env
        self.autoStart = autoStart
        self.autoRestartOnCrash = autoRestartOnCrash
        self.notifyOnCrash = notifyOnCrash
        self.startupDelayMs = startupDelayMs
        self.color = color
        self.snippets = snippets
    }
}

public struct WorkspaceConfig: Codable, Equatable, Sendable {
    public var layout: WorkspaceLayout
    public var servers: [ServerConfig]
    public var snippets: [QuickSnippet]?

    public init(
        layout: WorkspaceLayout = .grid2x2,
        servers: [ServerConfig] = [],
        snippets: [QuickSnippet]? = nil
    ) {
        self.layout = layout
        self.servers = servers
        self.snippets = snippets
    }
}

public struct ServerRuntimeInfo: Equatable, Sendable {
    public var serverId: String
    public var state: ServerState
    public var pid: pid_t?
    public var ports: [Int]
    public var cpuPercent: Double?
    public var memoryMb: Int?
    public var exitCode: Int32?
    public var startedAt: Date?
    public var restartCount: Int
    public var errorMessage: String?

    public init(
        serverId: String,
        state: ServerState = .stopped,
        pid: pid_t? = nil,
        ports: [Int] = [],
        cpuPercent: Double? = nil,
        memoryMb: Int? = nil,
        exitCode: Int32? = nil,
        startedAt: Date? = nil,
        restartCount: Int = 0,
        errorMessage: String? = nil
    ) {
        self.serverId = serverId
        self.state = state
        self.pid = pid
        self.ports = ports
        self.cpuPercent = cpuPercent
        self.memoryMb = memoryMb
        self.exitCode = exitCode
        self.startedAt = startedAt
        self.restartCount = restartCount
        self.errorMessage = errorMessage
    }
}

public struct PtyDimensions: Equatable, Sendable {
    public var cols: Int
    public var rows: Int

    public init(cols: Int = 100, rows: Int = 26) {
        self.cols = cols
        self.rows = rows
    }
}

public struct ServerCrashEvent: Sendable {
    public let serverId: String
    public let serverName: String
    public let exitCode: Int32
    public let autoRestart: Bool
    public let crashLoopPaused: Bool
}

public enum AnsiUtils {
    private static let ansiRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\x1B(?:\][^\x07\x1B]*(?:\x07|\x1B\\)|\[[0-?]*[ -/]*[@-~]|[@-Z\\-_])"#,
        options: []
    )

    public static func stripAnsi(_ input: String) -> String {
        guard let regex = ansiRegex else { return input }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: "")
    }
}

public enum PathUtils {
    public static func abbreviateHomePath(
        _ path: String,
        homePath: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "~" }
        let normalizedHome = homePath.hasSuffix("/") && homePath.count > 1
            ? String(homePath.dropLast())
            : homePath
        if trimmed == normalizedHome {
            return "~"
        }
        if trimmed.hasPrefix(normalizedHome + "/") {
            return "~" + trimmed.dropFirst(normalizedHome.count)
        }
        return trimmed
    }
}
