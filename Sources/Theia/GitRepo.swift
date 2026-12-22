import Foundation

/// Stand eines lokalen Klons im Vergleich zu seinem Gegenstück auf dem Server.
struct SyncStatus: Equatable {
    var behind = 0              // Commits, die nur auf dem Server liegen
    var ahead = 0               // Commits, die nur lokal liegen

    /// Nur wenn lokal keine eigenen Commits dazugekommen sind, geht das Aktualisieren ohne Zusammenführen.
    var canUpdate: Bool { behind > 0 && ahead == 0 }
}

enum SyncState: Equatable {
    case checking
    case known(SyncStatus)
    case unknown                // offline oder Branch ohne Gegenstück auf dem Server
}

struct Commit: Codable, Hashable {
    let sha: String
    let text: String
    let date: Date
}

/// Grundlage für den Git-Baum: der Stamm und was der Mac davon abweichend hat.
struct CommitHistory: Encodable {
    let trunk: [Commit]
    /// false: Branch ohne Gegenstück auf dem Server, der Stamm ist dann nur lokal
    let onServer: Bool
    /// Stelle im Stamm, an der der Mac steht oder abzweigt; nil, wenn sie weiter zurückliegt als der Stamm reicht
    let macBase: Int?
    /// Commits, die es nur auf dem Mac gibt, neueste zuerst
    let macOwn: [Commit]
}

/// Git-Befehle für einen lokalen Klon.
enum GitRepo {
    /// Fragt den Server nach neuen Commits. Ändert nur die Merker in `.git`, nie die Dateien im Ordner.
    static func fetch(_ folder: URL) async throws {
        _ = try await git(folder, [
            // Anmeldung über gh, ohne Nutzereingabe. Der leere Eintrag schaltet andere Helfer ab.
            "-c", "credential.https://github.com.helper=",
            "-c", "credential.https://github.com.helper=!gh auth git-credential",
            "-c", "http.lowSpeedLimit=1000", "-c", "http.lowSpeedTime=10",
            "fetch", "--quiet",
        ])
    }

    /// nil, wenn der aktuelle Branch kein Gegenstück auf dem Server hat.
    static func status(_ folder: URL) async throws -> SyncStatus? {
        let text = String(decoding: try await git(folder, ["status", "--porcelain=v2", "--branch", "--untracked-files=no"]), as: UTF8.self)
        var status = SyncStatus()
        var hasUpstream = false
        for line in text.split(separator: "\n") {
            if line.hasPrefix("# branch.ab ") {         // "# branch.ab +1 -2"
                let numbers = line.split(separator: " ").suffix(2).compactMap { Int($0) }
                guard numbers.count == 2 else { continue }
                status.ahead = numbers[0]
                status.behind = -numbers[1]
                hasUpstream = true
            }
        }
        return hasUpstream ? status : nil
    }

    /// Liest nur, was schon auf dem Mac liegt, ist also auch offline sofort da.
    static func history(_ folder: URL) async throws -> CommitHistory {
        // Frisch angelegte Repos haben noch keinen Commit. `git log HEAD` scheitert dann mit „bad revision“.
        guard try await hasCommits(folder) else {
            return CommitHistory(trunk: [], onServer: false, macBase: nil, macOwn: [])
        }
        guard let status = try await status(folder) else {
            return CommitHistory(trunk: try await log(folder, "HEAD", limit: 30), onServer: false, macBase: 0, macOwn: [])
        }
        // Weit genug zurück, damit auch die Stelle des Macs zu sehen ist, aber mit Obergrenze
        let trunk = try await log(folder, "@{upstream}", limit: min(max(30, status.behind + 10), 300))
        let own = status.ahead > 0 ? try await log(folder, "@{upstream}..HEAD", limit: 50) : []
        let base = String(decoding: try await git(folder, ["merge-base", "HEAD", "@{upstream}"]), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return CommitHistory(trunk: trunk, onServer: true, macBase: trunk.firstIndex { $0.sha == base }, macOwn: own)
    }

    private static func log(_ folder: URL, _ range: String, limit: Int) async throws -> [Commit] {
        let data = try await git(folder, ["log", "-n", "\(limit)", "--date-order", "--format=%H%x09%cI%x09%s", range, "--"])
        let formatter = ISO8601DateFormatter()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, let date = formatter.date(from: parts[1]) else { return nil }
            return Commit(sha: parts[0], text: parts[2], date: date)
        }
    }

    /// Holt die neuen Commits in den Ordner. `--ff-only` bricht lieber ab, als lokale Arbeit zu überschreiben.
    static func update(_ folder: URL) async throws {
        do {
            _ = try await git(folder, ["merge", "--ff-only", "--quiet", "@{upstream}"])
        } catch {
            let text = error.localizedDescription
            if text.contains("local changes") || text.contains("overwritten") {
                throw ShellError("Nicht aktualisiert, weil ungesicherte lokale Änderungen betroffen wären")
            }
            throw error
        }
    }

    /// false, solange der Branch noch keinen ersten Commit hat.
    private static func hasCommits(_ folder: URL) async throws -> Bool {
        do {
            _ = try await git(folder, ["rev-parse", "--verify", "--quiet", "HEAD"])
            return true
        } catch {
            // Ungeborener HEAD: `status` geht, `log` nicht. Andere Git-Fehler bleiben sichtbar.
            _ = try await git(folder, ["status", "--porcelain=v2", "--branch", "--untracked-files=no"])
            return false
        }
    }

    private static func git(_ folder: URL, _ arguments: [String]) async throws -> Data {
        // Ohne diese Option sperrt schon `git status` kurz den Index und kann andere Git-Befehle im Ordner stören.
        try await Shell.run("git", ["--no-optional-locks", "-C", folder.path] + arguments)
    }
}
