# Theia

Eigener Spotlight-Ersatz für macOS – Oberfläche mit shadcn/ui (React), dahinter eine kleine Swift-Hülle ohne Xcode-Projekt.

## Was er kann (v0.6)
- **Startseite:** Schwarze Fläche, die Suche sitzt in der Mitte. Rechts neben dem Suchfeld zeigt ein kleiner Punkt den Stand der Eingangs-Infos: grün aktuell, orange lädt, rot keine Verbindung zu Gaia. Darunter das letzte Projekt, darunter die Eingangs-Felder. Oben rechts öffnet ein Knopf die Projekte. Ansichten wachsen vom angeklickten Knopf Richtung Mitte, Suchvorschläge kommen aus dem Suchfeld. Die Suche ist ein schmales, abgerundetes Feld. Oben links sitzt ein kleines oranges IRIS-Gesicht, Theia steht über der Suche. Die Augenpunkte wandern nur wenig zur Maus. Eingangs-Felder klappen beim Annehmen zu
- **Eingang:** Offene Ideen, Aufgaben, Termine und Notizen aus Claude-Chats, direkt auf der Startseite. Unter dem Titel steht nur die Art. Rechts neben Annehmen führt ein Pfeil auf eine eigene Seite mit Titel, Bedeutung, Infos und Herkunft. Ideen und Input von Claude stehen als Vorschlag, nicht als Juans eigene Punkte. Rechts ein grüner Haken zum Annehmen, im Aufklapper daneben steht Nein in Rot. Ein angenommener Termin landet im Kalender. Nein nimmt den Punkt aus dem Eingang, speichert ihn als abgelehnt und legt ihn ins Wissen. Wissen geht ohne Rückfrage in IRIS
- **Planer:** Angenommene Punkte landen hier. Die Seite ist für den Moment, in dem gerade nichts zu tun ist: letzte Gedanken groß auf der Fläche, Aufgaben zum Abhaken, Notizen und Termine als Erinnerung. Kein Wochenplan. Zusammengehörige Punkte aus verschiedenen Chats stehen unter derselben Oberkategorie, etwa Küche, Verein, Kunst oder Italien-Urlaub, auch wenn einer eine Aufgabe und der andere ein Termin ist. Ein Klick zeigt Infos und Herkunft. Suche und MCP öffnen dieselbe Übersicht
- **Projekte:** Der Knopf oben rechts zeigt die Liste wie this.design: Bild links, Tags, Name → letzter Commit. Oben die Klone auf diesem Mac, darunter die Kategorie **andere** mit GitHub-Repos, die noch nicht lokal sind. Die tragen den Tag **extern**. Private Repos zeigen den Namen auf der Fläche, weil GitHub dafür kein Vorschaubild mit Namen liefert. Ein Klick klappt das Projekt auf. „Theia“ führt zurück. Darunter Name und Start, Infos, Todos aus `##todos`, History. Bei einem externen Repo holt **Download & Launch** den Klon und startet es
- **Neues Projekt:** Name eingeben, privat oder öffentlich, dann legt `gh` das Repo an und klont es nach `~/Projects/repos`
- **Apps:** Installierte Programme suchen und starten
- **Aufgeklapptes Projekt:** Name und Start bleiben oben. Darunter Infos und Stand, dann Todos aus `##todos`, darunter die History. „Launch“, „Update & Launch“ oder „Download & Launch“, im Menü daneben VS Code, Grok Build, Xcode, Claude Code (in Ghostty), Finder und GitHub
- **Git-Baum:** Ringe zeigen, wo GitHub und der Mac stehen. Fehlendes GitHub ist orange, der Mac blau, Windows violett. Lokale Änderungen werden beim Update nie überschrieben
- Repos, die noch fehlen, bleiben unter **andere**, bis man sie klont. Dann liegen sie unter `~/Projects/repos/<owner>/<repo>`
- **⌥ Leertaste** öffnet/schließt das Suchfenster (überall, auch über Vollbild-Apps)
- Apps und Projekte finden: Prefix, Wortanfänge, Initialen („vsc“ → Visual Studio Code), Fuzzy
- **Einfach lostippen** (oder ⌘K) sucht Projekte, Apps und als letzten Eintrag im Web
- **Suchen oder fragen:** Sätze wie „öffne die Projekte“ oder „zeig nur die Aufgaben“ nutzen die Theia-Funktionen. Zuerst greifen feste Befehle, sonst Claude Code, ohne Kontingent das lokale Qwen
- Pfeiltasten wählen, ↩ öffnet die Projektseite, dort startet ↩ das Projekt. ⌘↩ startet direkt aus der Übersicht. Esc geht zurück und schließt
- **Eingang:** holt offene Vorschläge von Gaia. Angenommenes liegt im Planer. Das Archiv kommt später
- **Widget auf dem Schreibtisch** (klein, mittel, groß): links das IRIS-Gesicht, rechts oben das letzte Projekt, darunter offene Punkte aus dem Eingang. Ein Klick öffnet Theia an der Stelle. Fällt der PC aus, bleibt der letzte gespeicherte Stand stehen. Hinzufügen: Rechtsklick auf den Schreibtisch → Widgets bearbeiten → Theia
- **Widget auf dem iPhone:** dieselbe App-Idee, Daten von Gaia über Tailscale. Der letzte Live-Stand bleibt auf dem Handy, bis Gaia wieder antwortet. `./scripts/make-ios.sh` baut und installiert. In der iPhone-App Adresse und Token aus `~/.iris/sync/config.json` eintragen, Tailscale verbinden, Widget auf den Home-Bildschirm legen
- Menüleisten-Symbol (Lupe mit Funken) zum Öffnen, Neu-Einlesen und Beenden

## Starten
```bash
xcode-select --install      # einmalig, falls Swift fehlt
gh auth login               # einmalig, für die Projektauswahl (brew install gh)
git clone https://github.com/Zorroinvader/Theia-Launcher.git && cd Theia-Launcher
(cd ui && pnpm install && pnpm build)   # Oberfläche bauen
swift run                   # Entwicklung: startet direkt aus dem Terminal
```

## Als echte App installieren
```bash
./scripts/make-app.sh       # → ~/Applications/Theia.app
```
Dann unter Systemeinstellungen → Allgemein → Anmeldeobjekte hinzufügen, damit er beim Login startet.

Schrift: Titel 26, Überschrift 20, Text 15. Nebensachen bleiben 15 und grau. Fläche orange, Schrift schwarz.

## Aufbau
| Datei | Aufgabe |
|---|---|
| `TheiaApp.swift` | Einstieg, App ohne Dock-Icon |
| `AppDelegate.swift` | Hotkey, Panel zeigen/verstecken, Tastatur, Menüleiste |
| `HotKey.swift` | Globaler Hotkey (Carbon, keine Extra-Rechte nötig) |
| `TheiaPanel.swift` | Randloses schwebendes Fenster |
| `AppIndex.swift` | Apps einlesen + Suchranking |
| `ProjectStore.swift` | GitHub-Repos laden, klonen, im Editor öffnen |
| `GitRepo.swift` | Stand eines Klons mit dem Server vergleichen, aktualisieren |
| `Shell.swift` | `gh` und `git` im Hintergrund starten |
| `RepoNotes.swift` | Liest aus der README, was das Projekt ist, und die Liste unter `##todos` |
| `WebUI.swift` | Zeigt die Oberfläche und verbindet sie mit Projekten, Suche und Programmen |
| `TheiaTools.swift` | Theia-Funktionen als Werkzeuge für die Suche |
| `TheiaAgent.swift` | Befehle verstehen: Regeln, Claude Code, sonst lokales Qwen |
| `TheiaMCP.swift` | Dieselben Werkzeuge als MCP auf `http://127.0.0.1:17321/mcp` |
| `Widget/TheiaWidget.swift` | Widget auf dem Schreibtisch (WidgetKit, SwiftUI), holt die Daten von `GET 127.0.0.1:17321/widget` |
| `ios/` | iPhone-App und Widget, liest den Eingang von Gaia im Tailscale-Netz |
| `scripts/make-ios.sh` | Baut die iPhone-App und legt sie aufs Gerät oder in den Simulator |
| `ui/` | Oberfläche: React, Tailwind, shadcn/ui |

## Todos
- Autostart einrichten
- Windows-Stand über IRIS
- Archiv mit Gaia

## Ideen für danach
- Claude-Anfragen direkt aus der Leiste (z. B. mit `?`-Präfix), Antwort als Popup
- Dateien aus `~/Projects` finden
- Befehle (`>`): Scripts, Shortcuts, System-Aktionen
- Rechner, Zwischenablage-Verlauf
- Nutzungsbasiertes Ranking (oft gestartete Apps nach oben)
