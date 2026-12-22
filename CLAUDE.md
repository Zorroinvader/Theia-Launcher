# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Juans eigener Spotlight-/Raycast-Ersatz für sein MacBook Air (M5, macOS).
Oberfläche mit shadcn/ui (React, Tailwind, Vite) in `ui/`, gezeigt in einer WKWebView. Darum eine kleine Swift-Hülle
(Swift Package, kein Xcode-Projekt, AppKit, macOS 14+). Juan will ausdrücklich kein SwiftUI mehr.

## Bauen & Testen
- `cd ui && pnpm build` – Typprüfung und Oberfläche bauen (`ui/dist/index.html`, eine Datei). Vor `swift run` nötig, `make-app.sh` macht es selbst
- `cd ui && pnpm dev` – Oberfläche im Browser mit Beispieldaten (`ui/src/demo.ts`), dort startet nichts wirklich
- `cd ui && pnpm dlx shadcn@latest add <name>` – weitere Komponenten holen. `ui/src/components/ui/` ist shadcn-Code, möglichst unverändert lassen
- `swift build` – kompilieren
- `swift run` – starten (Hotkey ⌥ Leertaste); läuft im Vordergrund, bis die App beendet wird. Vorher eine installierte Theia.app beenden, sonst konkurrieren beide um den Hotkey
- `./scripts/make-app.sh` – Release-Bundle, ad hoc signiert; ersetzt ~/Applications/Theia.app. Die `Info.plist` (Version, Bundle-ID, `LSUIElement`) steht nur in diesem Skript
- `INSTALL=0 ./scripts/make-app.sh` – baut nur `build/Theia.app`, ohne zu installieren
- `swift run Theia --show` – öffnet das Fenster beim Start ohne Hotkey
- Es gibt weder Test-Target noch Linter

## Architektur
- Accessory-App, kein Dock-Icon, NSStatusItem in der Menüleiste. Bei `swift run` sorgt `setActivationPolicy(.accessory)` dafür, im Bundle zusätzlich `LSUIElement`
- NSPanel `.nonactivatingPanel` → nimmt Tastatur an, ohne die aktive App zu deaktivieren
- Hotkey über Carbon `RegisterEventHotKey` (keine Bedienungshilfen-Freigabe nötig). `HotKey` nutzt eine feste ID und prüft sie im Handler nicht: Für einen zweiten Hotkey muss die Klasse erst erweitert werden

### Brücke zwischen Oberfläche und Swift
- `WebUI.swift` ↔ `ui/src/theia.ts`. JavaScript ruft `postMessage({method, value, …})` und bekommt eine Antwort, Swift schickt den Stand über `window.theiaReceive(json)`. Neue Funktion: Fall in `WebUI.handle` und Funktion in `theia.ts` ergänzen
- Die Seite darf nur IDs und Pfade nennen, die Swift selbst kennt (`project(_:)`, `index.apps`), und es wird keine fremde Seite geladen. So belassen
- Fehler kommen als abgelehntes Promise an und erscheinen als Toast
- `route.ts`: In Theia liegt die Ansicht im Speicher, nicht in der Adresse, weil WKWebView schnelle Adresswechsel verliert

### Projekte
- **Projekte sind Juans GitHub-Repos**, nicht die Ordner in `~/Projects`. `ProjectStore` holt sie samt letzten Commits in einer GraphQL-Abfrage über `gh api` (Anmeldung liegt bei `gh`, kein eigenes Token) und ordnet lokale Klone in `~/Projects/repos/<owner>/<repo>` über die `origin`-Adresse zu. Klone fremder Repos erscheinen zusätzlich. Letzter Stand liegt in `~/Library/Application Support/Theia/repos.json`
- **Zustand bewusst knapp** (Juans Wunsch): nur aktuell oder nicht, keine Zahlen zum Rückstand
- **Abgleich:** `ProjectStore.checkSync` macht `git fetch` höchstens einmal pro Minute und Projekt, nie zwei gleichzeitig im selben Ordner. Aktualisiert wird nur mit `merge --ff-only`, damit nie lokale Arbeit verloren geht
- **Git-Baum:** Stamm ist der Branch auf GitHub, Geräte hängen als Zweige daran (`History.devices`). Den Stand vom Windows-PC liefert später IRIS, die Oberfläche kann ihn schon anzeigen (`win`)
- **Infos und Todos:** `RepoNotes` liest die lokale README, sonst die auf GitHub. Erster Absatz ist, was das Projekt ist. Die Liste unter `##todos` sind die Todos. Die Oberfläche holt das über `about`
- **Befehle nur über `Shell.run`:** kein `waitUntilExit()`, das verpasst bei kurzen Befehlen gelegentlich das Ende und hängt dann für immer
- **Suche:** Punktestufen in `AppIndex.score`, gemischt in `TheiaTools.hits`. Die Web-Suche steht immer als letzter Eintrag
- **Fragen:** `TheiaTools` gibt die Theia-Funktionen als Werkzeuge frei. `TheiaAgent` nimmt zuerst feste Befehle, dann Claude Code, ohne Kontingent Ollama `qwen3.5:9b`. Die Seite ruft das über `ask`. Dasselbe MCP läuft lokal auf `http://127.0.0.1:17321/mcp`
- **Planer:** Angenommene Eingänge kommen von Gaia über `GET /planer`. Die Seite ist für den Moment ohne Aufgabe: letzte Gedanken groß, Aufgaben zum Abhaken, Notizen und Termine als Erinnerung. Kein Wochenplan. `list_planer` liefert dieselbe Übersicht. Letzter Eingang und Planer liegen in `~/Library/Application Support/Theia/inbox.json` und `planer.json`, damit Theia und das Widget den Stand auch ohne Gaia zeigen
- **Oberkategorien:** Die lokale KI in Gaia erkennt Vorhaben wie Küche, Verein, Kunst, Arbeit oder Italien-Radtour und fasst verwandte Punkte aus verschiedenen Chats zusammen. Eine Oberkategorie kann Idee, Aufgabe, Termin, Notiz und Vorschlag zugleich enthalten. Theia zeigt den Namen an Eingang, Planer und Suche
- **App-Index:** wird bei jedem Öffnen synchron auf dem Main Thread neu eingelesen (`AppDelegate.show`), muss also schnell bleiben

### Widget
- `Widget/TheiaWidget.swift` ist eine WidgetKit-Erweiterung, die einzige SwiftUI-Datei (Apple erlaubt Widgets nur so). Liegt außerhalb von `Sources/`, `swift build` sieht sie nicht. `make-app.sh` baut sie mit `swiftc` nach `Theia.app/Contents/PlugIns/TheiaWidget.appex`
- Braucht eine „Apple Development“-Signatur aus Xcode (kostenlose Apple-ID reicht), sonst baut das Skript die App ohne Widget, ad hoc signiert. Sandbox mit `network.client`, sonst keine Rechte
- Daten: `GET http://127.0.0.1:17321/widget` (`TheiaMCP.widgetFeed` → `WebUI.widgetFeed`). Ohne Gaia liefert Theia den letzten gespeicherten Stand. Läuft Theia nicht, schläft das Gesicht
- Links: `theia://open/<route>` → `AppDelegate.application(_:open:)` → `WebUI.open`. Nach dem Schließen des Panels `WidgetCenter.reloadAllTimelines()`
- iPhone: `ios/` ist eine eigene App mit Widget, weil ein Mac-Widget nicht aufs iPhone kommt. Daten kommen von Gaia (`GET /inbox`) über Tailscale, gleicher Token wie Theia. Der letzte Live-Stand liegt in der App Group und bleibt sichtbar, bis Gaia wieder antwortet. Bauen mit `./scripts/make-ios.sh`. Juan will auf dem Mac weiter kein SwiftUI; die iPhone-App und das Widget brauchen es

### Fenster und Tastatur
- Feste Größe in `TheiaPanel.size`. Das Panel bleibt bestehen und wird nur ein- und ausgeblendet. `theiaHidden` setzt die Seite zurück, `theiaShown` setzt den Fokus
- Pfeiltasten, ↩, Esc und Lostippen behandelt `App.tsx`. Nur ⌘C/V/X/A/Z laufen über den NSEvent-Monitor in `AppDelegate`, weil es kein Bearbeiten-Menü gibt
- Verliert das Panel den Tastaturfokus, schließt es sich (`windowDidResignKey`)

## Stil
- Leichtgewichtig, schnell, keine Abhängigkeiten ohne guten Grund
- **Aufbau** (Juans Wunsch): Start ist eine schwarze Fläche mit viel Raum: das kleine IRIS-Gesicht links, der große Schriftzug „Theia“ über der Suche, oben rechts der Knopf zu den Projekten. Die Suche sitzt immer in der Mitte, vertikal und horizontal. Rechts neben dem Suchfeld zeigt ein kleiner Punkt den Stand der Eingangs-Infos: grün aktuell, orange lädt, rot keine Verbindung. Darunter das letzte Projekt, darunter die Eingangs-Felder zur Auswahl, rechts Annehmen und im Aufklapper Nein. Unter dem Titel steht nur die Art. Rechts neben Annehmen führt ein Pfeil auf eine eigene Seite: oben der Titel, darunter was der Punkt heißt, die Infos und woher er kommt. Der Knopf oben rechts öffnet die Projekte wie this.design: Bild links, Tags, Name → letzter Commit, ohne Kacheln. Ein Klick klappt das Projekt auf: Name und Start, Infos, Todos aus `##todos`, History. „Theia“ führt zurück. „Neues Projekt“ legt per `gh repo create` ein Repo an und klont es. Ansichten wachsen vom angeklickten Knopf Richtung Mitte, Suchvorschläge kommen nacheinander aus dem Suchfeld, Eingangs-Felder klappen beim Annehmen oder Nein zu. Die Suche ist ein schmales, abgerundetes Feld. Ein oranges IRIS-Gesicht sitzt immer klein oben links, mit seltenem kurzem Jitter und RGB-Schatten. Über die Barcode-Wortmarke über der Suche läuft eine Scan-Linie von links nach rechts, mit Schatten. Die Augenpunkte wandern nur wenig zur Maus. Ab und zu zwinkert es, zeigt Sternaugen, macht ein Nickerchen, schläft mit wanderndem zZ oder versteckt sich, jeder Zustand mindestens fünf Sekunden
- **Farben:** Schwarzer Grund und helle Schrift wie this.design. Orange `#ff4421` bleibt Akzent. Der Mac ist blau, Windows violett
- **Wenig Text:** keine Zahlen, keine Wiederholungen, Alter nur wo es sich ändert, Merge-Titel gekürzt. Drei Schriftgrößen: Titel 26, Überschrift 20, Text 15. Nebensachen bleiben 15 und grau. Abschnitte mit 32 Abstand, Zusammengehöriges enger
- **Keine typischen KI-Merkmale:** keine leeren grauen Kacheln, keine Symbole oder Buchstaben in abgerundeten Quadraten, keine Badges, keine Verläufe, keine Webschrift. Projektkacheln tragen echten Inhalt
- **Aber auch nicht altbacken:** keine dichten Tabellen mit Trennlinien und Kleinschrift (Version 0.4 wirkte auf Juan wie Windows Vista)
- Schwarz als Standard, Texte auf Deutsch

Geplante Funktionen stehen in `README.md` unter „Ideen für danach“.
