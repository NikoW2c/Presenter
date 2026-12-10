#!/bin/bash
# Baut build/Presenter.app aus Presenter.swift.
# Signatur: ohne SIGN_ID ad hoc; mit festem Zertifikat behalten die Freigaben (Bedienungshilfen usw.) neue Builds:
#   SIGN_ID="Mein Zertifikat" ./build.sh
# Installieren: ./build.sh install  (kopiert nach ~/Applications und startet neu)
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Presenter.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O Presenter.swift -o "$APP/Contents/MacOS/Presenter"
"$APP/Contents/MacOS/Presenter" --selftest
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign "${SIGN_ID:--}" "$APP"
echo "Gebaut: $APP"

if [[ "${1:-}" == "install" ]]; then
    pkill -x Presenter || true
    rm -rf "$HOME/Applications/Presenter.app"
    mkdir -p "$HOME/Applications"
    cp -R "$APP" "$HOME/Applications/"
    open "$HOME/Applications/Presenter.app"
    echo "Installiert: ~/Applications/Presenter.app"
fi
