#!/bin/bash
# Test vernieuw.sh op een Mac met nagemaakte xcodebuild, devicectl, security en launchctl.
set -eu
src=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); export HOME="$t/home" CALLS="$t/calls" MODE="$t/mode"
work="$HOME/Garlmap Mobile"; mkdir -p "$t/bin" "$work"; : > "$CALLS"; echo goed > "$MODE"
cp -R "$src/vernieuw.sh" "$src/Garlmap.xcodeproj" "$work/"
p="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"; mkdir -p "$p"
prof() { echo "<plist version=\"1.0\"><dict><key>ExpirationDate</key><date>$2</date><key>Entitlements</key><dict><key>application-identifier</key><string>TEAM.$1</string></dict></dict></plist>"; }
prof nl.neogenetic.garlmap-mobile 2026-12-30T00:00:00Z > "$p/oud.mobileprovision"
prof nl.iemand.anders 2027-01-01T00:00:00Z > "$p/ander.mobileprovision"
prof nl.neogenetic.garlmap-mobile 2027-01-05T00:00:00Z > "$t/nieuw"
cat > "$t/bin/security" <<'X'
#!/bin/bash
cat "$4"
X
cat > "$t/bin/xcodebuild" <<X
#!/bin/bash
echo "bouw \$*" >> "$CALLS"
ls "$p" >> "$CALLS"
[ "\$(cat "$MODE")" = bouwfout ] && { echo "x: error: No Account for Team"; exit 65; }
mkdir -p build/xcode/Build/Products/Release-iphoneos/Garlmap.app
cp "$t/nieuw" build/xcode/Build/Products/Release-iphoneos/Garlmap.app/embedded.mobileprovision
cp "$t/nieuw" "$p/nieuw.mobileprovision"
X
cat > "$t/bin/xcrun" <<X
#!/bin/bash
if [ "\$2" = list ]; then
  s=connected; [ "\$(cat "$MODE")" = weg ] && s=unavailable
  echo "{\"result\":{\"devices\":[{\"identifier\":\"PAD\",\"hardwareProperties\":{\"deviceType\":\"iPad\"},\"connectionProperties\":{\"pairingState\":\"paired\",\"tunnelState\":\"connected\"}},{\"identifier\":\"FOON\",\"hardwareProperties\":{\"deviceType\":\"iPhone\"},\"connectionProperties\":{\"pairingState\":\"paired\",\"tunnelState\":\"\$s\"}}]}}" > "\$5"
else echo "installeer \$*" >> "$CALLS"; [ "\$(cat "$MODE")" != installfout ]; fi
X
for c in launchctl osascript; do printf '#!/bin/bash\necho "%s $*" >> "%s"\n' $c "$CALLS" > "$t/bin/$c"; done
chmod +x "$t/bin/"*; export PATH="$t/bin:$PATH"
cd "$work"
ok() { echo "ok: $1"; }; bad() { echo "FOUT: $1"; cat "$CALLS"; exit 1; }
out=$(./vernieuw.sh nu) && bad "zonder team"; [[ $out == *team* ]] || bad "melding team: $out"; ok "zonder team stopt hij"
sed -i '' 's/CODE_SIGN_STYLE = Automatic;/CODE_SIGN_STYLE = Automatic; DEVELOPMENT_TEAM = ABC123;/' Garlmap.xcodeproj/project.pbxproj
out=$(./vernieuw.sh nu) || bad "nu: $out"
[[ $out == *2027-01-05* ]] || bad "datum: $out"
grep -q 'installeer.*FOON' "$CALLS" || bad "verkeerd toestel"
[ ! -e "$p/oud.mobileprovision" ] && [ -e "$p/ander.mobileprovision" ] || bad "profielen"; ok "vernieuwt met nieuw profiel, laat andere met rust"
: > "$CALLS"; ./vernieuw.sh controle; [ ! -s "$CALLS" ] || bad "te vroeg"; ok "binnen 3 dagen niets"
st="$HOME/Library/Application Support/Garlmap Vernieuw"
echo $(( $(date +%s) - 4*86400 )) > "$st/gelukt"
echo bouwfout > "$MODE"; ./vernieuw.sh controle >/dev/null && bad "bouwfout"
[ -e "$p/nieuw.mobileprovision" ] || bad "profiel niet terug"; grep -q osascript "$CALLS" && bad "te vroege melding"; ok "bouwfout zet profiel terug"
echo $(( $(date +%s) - 6*86400 )) > "$st/gelukt"; echo weg > "$MODE"; rm -f "$st/gemeld"
./vernieuw.sh controle >/dev/null && bad weg; ./vernieuw.sh controle >/dev/null && bad weg
[ "$(grep -c osascript "$CALLS")" = 1 ] || bad "aantal meldingen"; ok "iPhone weg: een melding per dag"
echo installfout > "$MODE"; ./vernieuw.sh controle >/dev/null && bad installfout; [ "$(( ($(date +%s) - $(cat "$st/gelukt")) / 86400 ))" = 6 ] || bad "telt als gelukt"; ok "installatiefout telt niet als gelukt"
echo goed > "$MODE"; ./vernieuw.sh aan || bad aan
plutil -lint "$HOME/Library/LaunchAgents/nl.neogenetic.garlmap-vernieuw.plist"
[ "$(plutil -extract ProgramArguments.1 raw -o - "$HOME/Library/LaunchAgents/nl.neogenetic.garlmap-vernieuw.plist")" = "$PWD/vernieuw.sh" ] || bad pad
grep -q 'launchctl bootstrap' "$CALLS" || bad bootstrap; ok "aan"
./vernieuw.sh uit; [ ! -e "$HOME/Library/LaunchAgents/nl.neogenetic.garlmap-vernieuw.plist" ] || bad uit; ok "uit"
