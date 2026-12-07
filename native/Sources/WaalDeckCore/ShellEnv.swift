import Foundation

public final class ShellEnv {
    public static let shared = ShellEnv()

    private let lock = NSLock()
    private var cachedEnv: [String: String]?

    private let startMarker = Data("__WAALDECK_ENV_START__".utf8)
    private let endMarker = Data("__WAALDECK_ENV_END__".utf8)
    private let fallbackPaths = [
        "/opt/homebrew/bin",
        "/opt/homebrew/sbin",
        "/usr/local/bin",
        "/usr/local/sbin",
        "/usr/bin",
        "/bin",
        "/usr/sbin",
        "/sbin"
    ]

    private init() {}

    public var defaultShell: String {
        ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    }

    public func resolve(shellPath: String? = nil) -> [String: String] {
        lock.lock()
        if let cached = cachedEnv {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let resolved = probeLoginShellEnv(shellPath: shellPath ?? defaultShell)

        lock.lock()
        if cachedEnv == nil {
            cachedEnv = resolved
        }
        let result = cachedEnv ?? resolved
        lock.unlock()
        return result
    }

    private func buildFallbackEnv() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let existing = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        env["PATH"] = mergePaths(existing, fallbackPaths)
        return env
    }

    private func mergePaths(_ primary: [String], _ secondary: [String]) -> String {
        var seen = Set<String>()
        var merged: [String] = []
        for entry in primary + secondary where !entry.isEmpty {
            if seen.insert(entry).inserted {
                merged.append(entry)
            }
        }
        return merged.joined(separator: ":")
    }

    private func probeLoginShellEnv(shellPath: String) -> [String: String] {
        let fallback = buildFallbackEnv()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: shellPath)
        process.arguments = [
            "-ilc",
            "printf '__WAALDECK_ENV_START__'; /usr/bin/env -0; printf '__WAALDECK_ENV_END__'"
        ]

        var probeEnv = fallback
        probeEnv["SHELL_SESSIONS_DISABLE"] = "1"
        process.environment = probeEnv

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            semaphore.signal()
        }

        do {
            try process.run()
        } catch {
            return fallback
        }

        let waitResult = semaphore.wait(timeout: .now() + 4.5)
        if waitResult == .timedOut {
            process.terminate()
            return fallback
        }

        let rawData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        guard let parsed = parseNullDelimitedEnv(rawData), let rawPath = parsed["PATH"] else {
            return fallback
        }

        var finalEnv = parsed
        let parsedPaths = rawPath.split(separator: ":").map(String.init)
        finalEnv["PATH"] = mergePaths(parsedPaths, fallbackPaths)
        return finalEnv
    }

    private func parseNullDelimitedEnv(_ data: Data) -> [String: String]? {
        guard
            let startRange = data.range(of: startMarker),
            let endRange = data.range(of: endMarker, options: [], in: startRange.upperBound..<data.endIndex)
        else {
            return nil
        }

        let payload = data.subdata(in: startRange.upperBound..<endRange.lowerBound)
        let entries = payload.split(separator: 0, omittingEmptySubsequences: true)
        var parsed: [String: String] = [:]

        for entryData in entries {
            guard let line = String(data: Data(entryData), encoding: .utf8) else { continue }
            guard let eqIndex = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eqIndex])
            let value = String(line[line.index(after: eqIndex)...])
            if !key.isEmpty {
                parsed[key] = value
            }
        }

        return parsed.isEmpty ? nil : parsed
    }
}
