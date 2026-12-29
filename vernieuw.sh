#!/bin/bash
# Zet Garlmap opnieuw op de iPhone, zodat de app met een gratis Apple-account niet verloopt.
# Gebruik: ./vernieuw.sh aan | uit | nu | controle
set -uo pipefail
cd "$(dirname "$0")" || exit 1
here=$PWD
label=nl.neogenetic.garlmap-vernieuw
agent="$HOME/Library/LaunchAgents/$label.plist"
log="$HOME/Library/Logs/garlmap-vernieuw.log"
state="$HOME/Library/Application Support/Garlmap Vernieuw"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
app="$here/build/xcode/Build/Products/Release-iphoneos/Garlmap.app"
days=3
mkdir -p "$state/profielen" "$HOME/Library/Logs"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

say() { echo "$(date '+%Y-%m-%d %H:%M') $*"; }
notify() { osascript -e "display notification \"$1\" with title \"Garlmap\"" >/dev/null 2>&1; }
age() { # dagen sinds de laatste geslaagde keer
    local last; last=$(cat "$state/gelukt" 2>/dev/null || echo 0)
    echo $(( ($(date +%s) - last) / 86400 ))
}
fail() {
    say "Mislukt: $*"
    # Meld het hooguit een keer per dag, en pas als het begint te dringen.
    if [ "$(age)" -ge 5 ] && [ "$(cat "$state/gemeld" 2>/dev/null)" != "$(date +%F)" ]; then
        date +%F > "$state/gemeld"
        notify "Vernieuwen lukt niet: $*"
    fi
    exit 1
}
field() { plutil -extract "result.devices.$1" raw -o - "$tmp/devices.json" 2>/dev/null; }
find_iphone() {
    xcrun devicectl list devices --json-output "$tmp/devices.json" >/dev/null 2>&1 || return 1
    local i=0 id
    while id=$(field "$i.identifier"); do
        if [ "$(field "$i.hardwareProperties.deviceType")" = iPhone ] &&
           [ "$(field "$i.connectionProperties.pairingState")" = paired ] &&
           [ "$(field "$i.connectionProperties.tunnelState")" != unavailable ]; then
            echo "$id"; return 0
        fi
        i=$((i + 1))
    done
    return 1
}
restore() { mv -n "$state/profielen/"*.mobileprovision "$profiles/" 2>/dev/null; }

renew() {
    # Slaat over als er al een vernieuwing loopt; een slot ouder dan een uur telt niet meer.
    find "$state/bezig" -maxdepth 0 -mmin +60 -exec rmdir {} \; 2>/dev/null
    mkdir "$state/bezig" 2>/dev/null || { say "Er loopt al een vernieuwing."; exit 0; }
    trap 'rmdir "$state/bezig" 2>/dev/null; rm -rf "$tmp"' EXIT
    local phone bundle profile name end
    grep -q 'DEVELOPMENT_TEAM = [^;"]' Garlmap.xcodeproj/project.pbxproj ||
        fail "kies eerst in Xcode je team bij Signing & Capabilities"
    phone=$(find_iphone) || fail "iPhone niet gevonden op dit netwerk"
    bundle=$(sed -n 's/.*PRODUCT_BUNDLE_IDENTIFIER = "*\([^";]*\)"*;.*/\1/p' Garlmap.xcodeproj/project.pbxproj | head -1)
    # Xcode hergebruikt een profiel tot het verlopen is. Leg dat van Garlmap opzij, dan komt er een nieuw.
    restore
    for profile in "$profiles"/*.mobileprovision; do
        [ -f "$profile" ] || continue
        security cms -D -i "$profile" > "$tmp/profile.plist" 2>/dev/null || continue
        name=$(plutil -extract Entitlements.application-identifier raw -o - "$tmp/profile.plist" 2>/dev/null)
        [ "${name#*.}" = "$bundle" ] && mv -f "$profile" "$state/profielen/"
    done
    say "Bouwen en ondertekenen..."
    if ! xcodebuild -project Garlmap.xcodeproj -scheme Garlmap -configuration Release \
        -destination generic/platform=iOS -derivedDataPath build/xcode \
        -allowProvisioningUpdates clean build > "$tmp/build.log" 2>&1; then
        restore
        grep -E 'error:' "$tmp/build.log" | sort -u | head -5
        fail "bouwen of ondertekenen ging mis"
    fi
    rm -f "$state/profielen/"*.mobileprovision
    security cms -D -i "$app/embedded.mobileprovision" > "$tmp/new.plist" 2>/dev/null
    end=$(plutil -extract ExpirationDate raw -o - "$tmp/new.plist" 2>/dev/null)
    if ! xcrun devicectl device install app --device "$phone" "$app" > "$tmp/install.log" 2>&1; then
        tail -5 "$tmp/install.log"
        fail "installeren op de iPhone ging mis"
    fi
    date +%s > "$state/gelukt"
    say "Gelukt. De app is geldig tot ${end:-onbekend}."
}

case "${1:-}" in
nu) renew ;;
controle) # wordt elk uur door macOS gestart
    [ "$(age)" -lt "$days" ] && exit 0
    renew ;;
aan)
    case "$here/" in "$HOME/Documents/"*|"$HOME/Desktop/"*|"$HOME/Downloads/"*|"$HOME/Library/Mobile Documents/"*)
        echo "macOS schermt deze map af. Zet Garlmap-Mobile direct in je thuismap en probeer het opnieuw."; exit 1;; esac
    ("$here/vernieuw.sh" nu) || exit 1
    mkdir -p "$HOME/Library/LaunchAgents"
    plutil -create xml1 "$agent"
    plutil -insert Label -string "$label" "$agent"
    plutil -insert ProgramArguments -array "$agent"
    plutil -insert ProgramArguments.0 -string /bin/bash "$agent"
    plutil -insert ProgramArguments.1 -string "$here/vernieuw.sh" "$agent"
    plutil -insert ProgramArguments.2 -string controle "$agent"
    plutil -insert StartInterval -integer 3600 "$agent"
    plutil -insert RunAtLoad -bool true "$agent"
    plutil -insert StandardOutPath -string "$log" "$agent"
    plutil -insert StandardErrorPath -string "$log" "$agent"
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$agent" || exit 1
    echo "Aan. Je Mac kijkt elk uur en vernieuwt Garlmap om de $days dagen. Verslag: $log" ;;
uit)
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
    rm -f "$agent"
    echo "Uit. Garlmap wordt niet meer vanzelf vernieuwd." ;;
*) sed -n '2,3p' "$0"; exit 1 ;;
esac
