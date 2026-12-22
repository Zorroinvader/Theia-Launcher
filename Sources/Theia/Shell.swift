import Foundation

struct ShellError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum Shell {
    static func gh(_ arguments: [String]) async throws -> Data {
        try await run("gh", arguments)
    }

    /// Claude Code liegt oft unter ~/.local/bin und braucht die normale Benutzerumgebung für die Anmeldung.
    /// Kontingentfehler stehen oft in stdout, auch wenn der Prozess mit Fehler endet.
    static func claude(_ arguments: [String]) async throws -> Data {
        try await run("claude", arguments, extraEnv: true, keepStdoutOnFailure: true)
    }

    /// Startet ein Programm im Hintergrund. Als App gestartet kennt Theia den Homebrew-Pfad nicht, daher feste Orte.
    static func run(_ tool: String, _ arguments: [String], extraEnv: Bool = false, keepStdoutOnFailure: Bool = false) async throws -> Data {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = ["/opt/homebrew/bin/", "/usr/local/bin/", home + "/.local/bin/", "/usr/bin/"].map { $0 + tool }
        guard let path = candidates.first(where: FileManager.default.isExecutableFile) else {
            throw ShellError("\(tool) fehlt (brew install \(tool))")
        }
        return try await withCheckedThrowingContinuation { continuation in
            // Eigener Thread, weil das Lesen blockiert und sonst die wenigen Threads von Swift Concurrency belegt.
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try runBlocking(tool, path, arguments, extraEnv: extraEnv, keepStdoutOnFailure: keepStdoutOnFailure) })
            }
        }
    }

    private static func runBlocking(_ tool: String, _ path: String, _ arguments: [String], extraEnv: Bool, keepStdoutOnFailure: Bool) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["PATH"] = extraEnv
            ? "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            : "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["GH_PROMPT_DISABLED"] = "1"
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes -o ConnectTimeout=10"
        env["LC_ALL"] = "en_US.UTF-8"       // GitRepo erkennt Fehler am englischen Text
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err

        // Nicht `waitUntilExit()`: Das verpasst bei sehr kurzen Befehlen gelegentlich das Ende und wartet dann ewig.
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()

        // Beide Ausgaben gleichzeitig lesen, sonst kann eine volle Pipe den Prozess blockieren.
        var errorData = Data()
        let errorRead = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            errorData = err.fileHandleForReading.readDataToEndOfFile()
            errorRead.signal()
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        errorRead.wait()
        exited.wait()

        guard process.terminationStatus == 0 else {
            if keepStdoutOnFailure, !data.isEmpty { return data }
            let stderr = String(decoding: errorData, as: UTF8.self)
            let stdout = String(decoding: data, as: UTF8.self)
            let lines = (stderr.isEmpty ? stdout : stderr).split(whereSeparator: \.isNewline)
            let line = lines.first { $0.contains("fatal:") || $0.contains("error:") } ?? lines.last
            throw ShellError(line.map(String.init) ?? "\(tool) ist fehlgeschlagen")
        }
        return data
    }
}
