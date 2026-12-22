import AppKit

struct AppItem: Hashable {
    let url: URL
    let name: String
    let lowerName: String
}

/// Liest installierte Apps ein und durchsucht sie (Prefix > Wortanfang > Initialen > enthält > fuzzy).
final class AppIndex {
    private(set) var apps: [AppItem] = []

    private let searchDirs = [
        "/Applications",
        "/System/Applications",
        "/System/Applications/Utilities",
        NSHomeDirectory() + "/Applications",
    ]

    func reload() {
        let fm = FileManager.default
        var seen = Set<String>()
        var result: [AppItem] = []

        for dir in searchDirs {
            guard let enumerator = fm.enumerator(
                at: URL(fileURLWithPath: dir),
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in enumerator {
                if url.pathExtension == "app" {
                    let name = url.deletingPathExtension().lastPathComponent
                    if seen.insert(name.lowercased()).inserted {
                        result.append(AppItem(url: url, name: name, lowerName: name.lowercased()))
                    }
                    enumerator.skipDescendants()
                } else if enumerator.level >= 2 {
                    enumerator.skipDescendants()   // max. eine Ordnerebene tief
                }
            }
        }
        apps = result
    }

    func search(_ query: String, limit: Int = 7) -> [AppItem] {
        let q = query.lowercased()
        return apps
            .compactMap { app -> (AppItem, Int)? in
                guard let s = Self.score(name: app.lowerName, query: q) else { return nil }
                return (app, s)
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name.count < $1.0.name.count }
            .prefix(limit)
            .map { $0.0 }
    }

    static func score(name: String, query q: String) -> Int? {
        if name == q { return 1000 }
        if name.hasPrefix(q) { return 800 }
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "." })
        if words.contains(where: { $0.hasPrefix(q) }) { return 600 }
        let initials = String(words.compactMap { $0.first })
        if initials.hasPrefix(q) { return 500 }
        if name.contains(q) { return 400 }

        // Fuzzy: alle Buchstaben der Suche in Reihenfolge enthalten
        var iterator = name.makeIterator()
        var gaps = 0
        for ch in q {
            var found = false
            while let c = iterator.next() {
                if c == ch { found = true; break }
                gaps += 1
            }
            if !found { return nil }
        }
        return max(1, 200 - gaps * 5)
    }
}
