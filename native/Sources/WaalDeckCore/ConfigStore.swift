import Foundation

public final class ConfigStore {
    public let fileURL: URL
    private let legacyFileURL: URL?

    public init(customFileURL: URL? = nil) {
        if let customFileURL {
            self.fileURL = customFileURL
            self.legacyFileURL = nil
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.fileURL = appSupport
                .appendingPathComponent("WaalDeck", isDirectory: true)
                .appendingPathComponent("waaldeck-config.json")
            self.legacyFileURL = appSupport
                .appendingPathComponent("waaldeck", isDirectory: true)
                .appendingPathComponent("waaldeck-config.json")
        }
    }

    public static func defaultGlobalSnippets() -> [QuickSnippet] {
        [
            QuickSnippet(id: "snip-git-status", label: "git status", command: "git status", sendEnter: true),
            QuickSnippet(id: "snip-git-pull", label: "git pull", command: "git pull", sendEnter: true),
            QuickSnippet(id: "snip-npm-install", label: "npm install", command: "npm install", sendEnter: true)
        ]
    }

    public static func defaultConfig() -> WorkspaceConfig {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return WorkspaceConfig(
            layout: .grid2x2,
            servers: [
                ServerConfig(id: "server-1", name: "Frontend", cwd: home, command: "", startupDelayMs: 0, color: "emerald"),
                ServerConfig(id: "server-2", name: "Backend API", cwd: home, command: "", startupDelayMs: 0, color: "sky"),
                ServerConfig(id: "server-3", name: "Worker", cwd: home, command: "", startupDelayMs: 0, color: "violet"),
                ServerConfig(id: "server-4", name: "Database / Proxy", cwd: home, command: "", startupDelayMs: 0, color: "amber")
            ],
            snippets: defaultGlobalSnippets()
        )
    }

    public static func normalize(_ config: WorkspaceConfig) -> WorkspaceConfig {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var usedColors: [String] = []
        let normalizedServers = config.servers.enumerated().map { idx, srv -> ServerConfig in
            let id = srv.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = srv.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let cwd = srv.cwd.trimmingCharacters(in: .whitespacesAndNewlines)
            let shell = srv.shell?.trimmingCharacters(in: .whitespacesAndNewlines)
            let delay = (srv.startupDelayMs ?? 0) > 0 ? srv.startupDelayMs! : 0
            let rawColor = srv.color?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedColor: String
            if let rawColor, !rawColor.isEmpty {
                resolvedColor = rawColor
            } else {
                resolvedColor = ServerColorGenerator.generateUniqueHexColor(excluding: usedColors)
            }
            usedColors.append(resolvedColor)

            var cleanedEnv: [String: String]?
            if let env = srv.env {
                var dict: [String: String] = [:]
                for (k, v) in env {
                    let cleanKey = k.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanKey.isEmpty {
                        dict[cleanKey] = v
                    }
                }
                if !dict.isEmpty {
                    cleanedEnv = dict
                }
            }

            let cleanedSnippets = srv.snippets.map { sanitizeSnippets($0) }

            return ServerConfig(
                id: id.isEmpty ? "server-\(Int(Date().timeIntervalSince1970))-\(idx)" : id,
                name: name.isEmpty ? "Server \(idx + 1)" : name,
                cwd: cwd.isEmpty ? home : cwd,
                command: srv.command,
                shell: (shell?.isEmpty == false) ? shell : nil,
                env: cleanedEnv,
                autoStart: srv.autoStart ?? false,
                autoRestartOnCrash: srv.autoRestartOnCrash ?? false,
                notifyOnCrash: srv.notifyOnCrash ?? true,
                startupDelayMs: delay,
                color: resolvedColor,
                snippets: (cleanedSnippets?.isEmpty == false) ? cleanedSnippets : nil
            )
        }

        let normalizedSnippets = config.snippets != nil
            ? sanitizeSnippets(config.snippets!)
            : defaultGlobalSnippets()

        return WorkspaceConfig(
            layout: config.layout,
            servers: normalizedServers,
            snippets: normalizedSnippets
        )
    }

    public static func reorderServers(
        _ servers: [ServerConfig],
        movingId: String,
        toId: String
    ) -> [ServerConfig] {
        guard movingId != toId,
              let fromIdx = servers.firstIndex(where: { $0.id == movingId }),
              let toIdx = servers.firstIndex(where: { $0.id == toId })
        else {
            return servers
        }
        var next = servers
        let moved = next.remove(at: fromIdx)
        next.insert(moved, at: toIdx)
        return next
    }

    public static func restoreServerOrder(
        _ servers: [ServerConfig],
        orderIds: [String]
    ) -> [ServerConfig] {
        var byId: [String: ServerConfig] = [:]
        for srv in servers {
            byId[srv.id] = srv
        }
        var restored: [ServerConfig] = []
        var placed = Set<String>()
        for id in orderIds {
            if let srv = byId[id] {
                restored.append(srv)
                placed.insert(id)
            }
        }
        for srv in servers where !placed.contains(srv.id) {
            restored.append(srv)
        }
        return restored
    }

    private static func sanitizeSnippets(_ list: [QuickSnippet]) -> [QuickSnippet] {
        var result: [QuickSnippet] = []
        for (idx, item) in list.enumerated() {
            let cmd = item.command.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cmd.isEmpty else { continue }
            let label = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let id = item.id.trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(
                QuickSnippet(
                    id: id.isEmpty ? "snip-\(Int(Date().timeIntervalSince1970))-\(idx)" : id,
                    label: label.isEmpty ? String(cmd.prefix(24)) : label,
                    command: cmd,
                    sendEnter: item.sendEnter ?? true
                )
            )
        }
        return result
    }

    public func load() -> WorkspaceConfig {
        let decoder = JSONDecoder()

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? decoder.decode(WorkspaceConfig.self, from: data) {
            return Self.normalize(decoded)
        }

        // Seamless migration from Electron `waaldeck` folder if present
        if let legacyFileURL,
           let legacyData = try? Data(contentsOf: legacyFileURL),
           let decoded = try? decoder.decode(WorkspaceConfig.self, from: legacyData) {
            let normalized = Self.normalize(decoded)
            _ = try? save(normalized)
            return normalized
        }

        let initial = Self.defaultConfig()
        _ = try? save(initial)
        return initial
    }

    @discardableResult
    public func save(_ config: WorkspaceConfig) throws -> WorkspaceConfig {
        let normalized = Self.normalize(config)
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var data = try encoder.encode(normalized)
        data.append(contentsOf: "\n".utf8)
        try data.write(to: fileURL, options: .atomic)
        return normalized
    }

    public func exportTo(url: URL, config: WorkspaceConfig) throws {
        let normalized = Self.normalize(config)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var data = try encoder.encode(normalized)
        data.append(contentsOf: "\n".utf8)
        try data.write(to: url, options: .atomic)
    }

    public func importFrom(url: URL, replace: Bool) throws -> (config: WorkspaceConfig, addedCount: Int) {
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode(WorkspaceConfig.self, from: data)
        let imported = Self.normalize(decoded)

        if replace {
            let saved = try save(imported)
            return (saved, saved.servers.count)
        }

        return try mergeConfig(imported)
    }

    public func mergeConfig(_ imported: WorkspaceConfig) throws -> (config: WorkspaceConfig, addedCount: Int) {
        let current = load()
        let normalizedImported = Self.normalize(imported)

        var existingIds = Set(current.servers.map { $0.id })
        var existingSigs = Set(current.servers.map { "\($0.name)::\($0.cwd)::\($0.command)" })
        var usedColors = current.servers.compactMap(\.color)
        var nextServers = current.servers
        var addedCount = 0

        for (idx, srv) in normalizedImported.servers.enumerated() {
            let sig = "\(srv.name)::\(srv.cwd)::\(srv.command)"
            if existingSigs.contains(sig) { continue }

            var nextId = srv.id
            if existingIds.contains(nextId) {
                nextId = "server-\(Int(Date().timeIntervalSince1970))-\(idx)"
            }
            existingIds.insert(nextId)
            existingSigs.insert(sig)

            var copy = srv
            copy.id = nextId
            if copy.color == nil || ServerColorGenerator.isColorUsed(copy.color, in: usedColors) {
                copy.color = ServerColorGenerator.generateUniqueHexColor(excluding: usedColors)
            }
            if let assigned = copy.color {
                usedColors.append(assigned)
            }
            nextServers.append(copy)
            addedCount += 1
        }

        let currentSnippets = current.snippets ?? []
        var existingCmds = Set(currentSnippets.map { $0.command })
        var nextSnippets = currentSnippets
        for snip in normalizedImported.snippets ?? [] {
            if !existingCmds.contains(snip.command) {
                existingCmds.insert(snip.command)
                nextSnippets.append(snip)
            }
        }

        let saved = try save(
            WorkspaceConfig(
                layout: current.layout,
                servers: nextServers,
                snippets: nextSnippets
            )
        )
        return (saved, addedCount)
    }
}
