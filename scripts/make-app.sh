#!/bin/bash
# Baut Theia.app (Release) samt Widget für den Schreibtisch. Standard: legt sie nach ~/Applications.
# CI setzt INSTALL=0, dann bleibt das Bundle unter build/Theia.app.
#
# Das Widget braucht eine echte Signatur ("Apple Development" aus Xcode, kostenlose Apple-ID reicht).
# Fehlt sie, entsteht die App ohne Widget und ad hoc signiert wie bisher.
# Eigene Identität: SIGN_IDENTITY="Apple Development: …" ./scripts/make-app.sh
set -e
cd "$(dirname "$0")/.."
INSTALL="${INSTALL:-1}"
VERSION="0.7.0"
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ { print $2; exit }')}"

(cd ui && pnpm install --frozen-lockfile --silent && pnpm build)
swift build -c release
BIN=".build/release/Theia"
APP="build/Theia.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Theia"
mkdir -p "$APP/Contents/Resources"
cp ui/dist/index.html "$APP/Contents/Resources/index.html"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Theia</string>
    <key>CFBundleIdentifier</key><string>com.juanwiegmann.theia</string>
    <key>CFBundleExecutable</key><string>Theia</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key><string>com.juanwiegmann.theia</string>
            <key>CFBundleURLSchemes</key><array><string>theia</string></array>
        </dict>
    </array>
    <key>NSCalendarsFullAccessUsageDescription</key><string>Theia liest den Kalender für Gaia und trägt angenommene Termine ein.</string>
    <key>NSCalendarsUsageDescription</key><string>Theia liest den Kalender für Gaia und trägt angenommene Termine ein.</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key><true/>
    </dict>
</dict>
</plist>
PLIST

# --- Widget (WidgetKit-Erweiterung, Quellcode in Widget/) ---
if [[ -n "$IDENTITY" ]]; then
    EXT="$APP/Contents/PlugIns/TheiaWidget.appex"
    mkdir -p "$EXT/Contents/MacOS"
    # Einstieg ist NSExtensionMain wie bei Xcode, sonst kann macOS die Erweiterung nicht richtig starten.
    xcrun swiftc -O -parse-as-library -application-extension \
        -Xlinker -e -Xlinker _NSExtensionMain \
        -target arm64-apple-macos14.0 -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
        -module-name TheiaWidget Widget/*.swift -o "$EXT/Contents/MacOS/TheiaWidget"

    cat > "$EXT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>TheiaWidget</string>
    <key>CFBundleDisplayName</key><string>Theia</string>
    <key>CFBundleIdentifier</key><string>com.juanwiegmann.theia.widget</string>
    <key>CFBundleExecutable</key><string>TheiaWidget</string>
    <key>CFBundlePackageType</key><string>XPC!</string>
    <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
    </dict>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key><true/>
    </dict>
</dict>
</plist>
PLIST

    # Widgets laufen in der Sandbox. Netzwerk nur, um Theia auf 127.0.0.1 zu fragen.
    ENT="build/TheiaWidget.entitlements"
    cat > "$ENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.app-sandbox</key><true/>
    <key>com.apple.security.network.client</key><true/>
</dict>
</plist>
PLIST
    codesign --force --sign "$IDENTITY" --entitlements "$ENT" "$EXT"
    codesign --force --sign "$IDENTITY" "$APP"
    echo "Signiert mit: $IDENTITY (mit Widget)"
else
    codesign --force --sign - "$APP"
    echo "Keine Apple-Development-Signatur gefunden: App ohne Widget gebaut."
    echo "In Xcode unter Einstellungen → Accounts mit der Apple-ID anmelden und ein Zertifikat anlegen."
fi

if [[ "$INSTALL" == "1" ]]; then
    mkdir -p ~/Applications
    rm -rf ~/Applications/Theia.app ~/Applications/Launcher.app
    cp -R "$APP" ~/Applications/
    # Widget bei macOS anmelden, damit es in der Galerie erscheint.
    if [[ -d ~/Applications/Theia.app/Contents/PlugIns/TheiaWidget.appex ]]; then
        LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
        # Die Kopie unter build/ hat dieselbe ID und soll nicht mit der installierten konkurrieren.
        "$LSREGISTER" -u "$PWD/$APP" || true
        "$LSREGISTER" -f -R -trusted ~/Applications/Theia.app || true
        pluginkit -a ~/Applications/Theia.app/Contents/PlugIns/TheiaWidget.appex || true
        # Die Anmeldung läuft im Hintergrund, darum kurz nachsehen, ob sie angekommen ist.
        REGISTERED=0
        for _ in {1..20}; do
            if pluginkit -m -A -i com.juanwiegmann.theia.widget | grep -q theia; then REGISTERED=1; break; fi
            sleep 0.5
        done
        if [[ "$REGISTERED" == "1" ]]; then
            echo "Widget angemeldet. Hinzufügen: Rechtsklick auf den Schreibtisch → Widgets bearbeiten → Theia"
        else
            echo "Achtung: macOS hat das Widget nicht angemeldet. Theia.app einmal öffnen und das Skript erneut starten."
        fi
    fi
    echo "Fertig: ~/Applications/Theia.app"
else
    echo "Fertig: $APP"
fi
