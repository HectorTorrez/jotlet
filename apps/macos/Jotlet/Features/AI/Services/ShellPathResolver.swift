import Foundation

/// Resolves executable paths for GUI-launched macOS apps whose inherited `PATH`
/// usually omits Homebrew, `~/.local/bin`, nvm, volta, bun, etc.
enum ShellPathResolver {
    static func defaultSearchDirectories(home: String = NSHomeDirectory()) -> [String] {
        [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "\(home)/.npm-global/bin",
            "\(home)/.bun/bin",
            "\(home)/.volta/bin",
            "\(home)/.cargo/bin",
            "\(home)/.nvm/current/bin",
            "/usr/bin",
            "/bin"
        ]
    }

    /// Reads the user's login-shell `PATH` and merges it with standard tool directories.
    static func resolveSearchPaths(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: String = NSHomeDirectory()
    ) -> [String] {
        var directories: [String] = []
        var seen: Set<String> = []

        func appendPaths(from pathString: String?) {
            guard let pathString else { return }
            for entry in pathString.split(separator: ":").map(String.init) where !entry.isEmpty {
                let expanded = (entry as NSString).expandingTildeInPath
                if seen.insert(expanded).inserted {
                    directories.append(expanded)
                }
            }
        }

        appendPaths(from: readLoginShellPath(environment: environment))
        appendPaths(from: environment["PATH"])
        for directory in defaultSearchDirectories(home: home) where seen.insert(directory).inserted {
            directories.append(directory)
        }
        return directories
    }

    static func findExecutable(
        named binaryName: String,
        customPath: String = "",
        searchPaths: [String],
        fileManager: FileManager = .default
    ) -> String? {
        let trimmedCustom = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            let expanded = (trimmedCustom as NSString).expandingTildeInPath
            if fileManager.isExecutableFile(atPath: expanded) {
                return expanded
            }
            return nil
        }

        for directory in searchPaths {
            let candidate = (directory as NSString).appendingPathComponent(binaryName)
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    static func mergedEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment,
        searchPaths: [String]
    ) -> [String: String] {
        var env = base
        env["PATH"] = searchPaths.joined(separator: ":")
        return env
    }

    private static func readLoginShellPath(environment: [String: String]) -> String? {
        let shell = environment["SHELL"] ?? "/bin/zsh"
        guard FileManager.default.isExecutableFile(atPath: shell) else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-lc", "printf '%s' \"$PATH\""]

        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let deadline = Date().addingTimeInterval(1.5)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            process.terminate()
            return nil
        }

        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !output.isEmpty else {
            return nil
        }
        return output
    }
}
