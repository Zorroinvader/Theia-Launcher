#!/bin/bash
# Baut die iPhone-App samt Widget. Ohne Gerät landet sie im Simulator.
# Aufs echte iPhone: Gerät per Kabel oder WLAN verbinden, dann ./scripts/make-ios.sh
set -e
cd "$(dirname "$0")/.."
# Projektnamen aus dem letzten Theia-Stand, ohne Zugang auf dem Handy.
python3 - <<'PY'
import json
from pathlib import Path
cache = Path.home() / "Library/Application Support/Theia/repos.json"
rows = json.loads(cache.read_text()) if cache.exists() else []
lines = ["enum ProjectSnapshot {", "    static let repos: [GitHubRepo] = ["]
for row in rows[:8]:
    full = str(row.get("nameWithOwner") or "")
    name = full.split("/")[-1]
    if not name:
        continue
    lines.append(f'        GitHubRepo(id: "{full}", name: "{name}"),')
lines += ["    ]", "}", ""]
Path("ios/Shared/ProjectSnapshot.swift").write_text("\n".join(lines))
print("Projekte:", min(len(rows), 8))
PY
PROJECT="ios/TheiaPhone.xcodeproj"
SCHEME="TheiaPhone"
DERIVED="ios/build"

if DEVICE=$(xcrun devicectl list devices 2>/dev/null | awk '/connected/ && $0 !~ /[Ss]imulator/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-Fa-f-]{20,}$/) { print $i; exit } }') && [[ -n "$DEVICE" ]]; then
    DEST="id=$DEVICE"
    echo "Gerät: $DEVICE"
else
    SIM="${SIM:-iPhone 18 Pro}"
    DEST="platform=iOS Simulator,name=$SIM"
    echo "Kein iPhone verbunden, Simulator: $SIM"
    xcrun simctl boot "$SIM" 2>/dev/null || true
fi

xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
    -destination "$DEST" -derivedDataPath "$DERIVED" \
    -allowProvisioningUpdates \
    build

APP=$(find "$DERIVED/Build/Products" -name 'Theia.app' -type d | head -1)
if [[ "$DEST" == platform=iOS\ Simulator* ]]; then
    xcrun simctl install booted "$APP"
    xcrun simctl launch booted com.juanwiegmann.theia.ios
    echo "Im Simulator: Theia. Widget: Home-Bildschirm gedrückt halten → Widget hinzufügen → Theia"
else
    xcrun devicectl device install app --device "$DEVICE" "$APP"
    echo "Auf dem iPhone: Theia öffnen, Token eintragen, Widget auf den Home-Bildschirm legen."
fi
