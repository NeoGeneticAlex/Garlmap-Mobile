#!/bin/bash
# Installs the app in a running emulator and plays real files with it
set -uo pipefail
cd "$(dirname "$0")"
app=nl.neogenetic.garlmap
mkdir -p shots music
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "OK   $1"; else echo "FAIL $1: '$2' is not '$3'"; failed=1; fi
}
playing() {
    adb shell dumpsys media_session | tr -d '\r' | grep -A25 "$app" | grep -oE 'state=PLAYING|state=PAUSED' | head -1
}
title() {
    adb shell dumpsys media_session | tr -d '\r' | grep -A40 "$app" | grep -oE 'description=[^,]*' | head -1 | cut -d= -f2
}
link() { adb shell "am start -W -a android.intent.action.VIEW -d '$1' $app" > /dev/null; }
shot() { adb exec-out screencap -p > "shots/$1.png"; }

n=0
for artist in "Noorderlicht" "De Vuurtoren" "Zilverberg" "Kaap Hoorn"; do
    for track in 1 2 3; do
        n=$((n + 1))
        ffmpeg -loglevel error -y -f lavfi -i "sine=f=$((200 + n * 40)):d=8" -metadata title="Lied $n" \
            -metadata artist="$artist" -metadata album="Album $artist" -metadata track="$track/3" \
            -metadata genre="$([ $((n % 2)) = 0 ] && echo Metal || echo Pop)" -metadata date="$((1980 + n))" \
            "music/$n.mp3"
    done
done
# The storage is not always ready yet when the emulator says it is
for attempt in $(seq 1 20); do
    adb shell mkdir -p /sdcard/Music/Test && adb push music/. /sdcard/Music/Test/ > /dev/null 2>&1 \
        && [ "$(adb shell ls /sdcard/Music/Test | grep -c mp3)" = 12 ] && break
    sleep 3
done
for attempt in $(seq 1 20); do
    adb shell content call --method scan_volume --uri content://media --arg external_primary > /dev/null 2>&1
    [ "$(adb shell content query --uri content://media/external/audio/media --projection title | grep -c 'Lied')" = 12 ] && break
    sleep 3
done
adb install -r Garlmap.apk
adb shell pm grant $app android.permission.READ_MEDIA_AUDIO
adb shell pm grant $app android.permission.POST_NOTIFICATIONS
adb logcat -c
adb shell settings put global hide_error_dialogs 1

adb shell am start -W -n $app/.MainActivity
sleep 6
shot start
link garlmap://mix
sleep 4
shot speler
check "a mix plays" "$(playing)" "state=PLAYING"
first=$(title); echo "speelt: $first"
sleep 9
second=$(title); echo "speelt: $second"
check "goes to the next song" "$([ -n "$second" ] && [ "$first" != "$second" ] && echo yes)" "yes"

adb shell input keyevent KEYCODE_HOME
sleep 18
check "plays on in the background" "$(playing)" "state=PLAYING"
echo "speelt: $(title)"
adb shell input keyevent KEYCODE_MEDIA_PAUSE
sleep 2
check "media key pauses" "$(playing)" "state=PAUSED"

link 'garlmap://rule?q=artist:kaap%20order=date%20asc=no'
sleep 3
check "a rule plays" "$(title)" "Lied 12"
size=$(adb shell wm size | tr -d '\r' | grep -oE '[0-9]+x[0-9]+' | tail -1)
width=${size%x*}; height=${size#*x}
for tab in 1 2 3; do
    adb shell input tap $((width * (2 * tab + 1) / 8)) $((height - 150))
    sleep 3
    if [ $tab = 2 ]; then
        shot zoeken-leeg
        adb shell input tap $((width / 2)) $((height / 11))
        sleep 1
        adb shell input text 'genre:metal'
        sleep 3
    fi
    shot "tab-$tab"
    [ $tab = 2 ] && adb shell input keyevent KEYCODE_BACK && sleep 1
done
# The list opens with what comes next, the second tab has what was played
adb shell input tap $((width * 3 / 8)) $((height - 150))
sleep 2
shot hierna
adb shell input tap $((width * 3 / 4)) $((height / 12))
sleep 2
shot eerder
adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
history=$(adb shell cat /sdcard/ui.xml | grep -oE 'text="Lied [0-9]+"' | wc -l)
check "shows what was played" "$([ "$history" -ge 2 ] && echo yes)" "yes"
ffmpeg -loglevel error -y -f lavfi -i "sine=f=300:d=200" -metadata title="Lang" -metadata artist="Lang" music/lang.mp3
adb push music/lang.mp3 /sdcard/Music/Test/ > /dev/null
adb shell content call --method scan_volume --uri content://media --arg external_primary > /dev/null
sleep 2
adb shell am force-stop $app
adb logcat -c
adb shell am start -W -n $app/.MainActivity > /dev/null
sleep 6
shot herstart
check "app runs after a restart" "$(adb shell pidof $app | grep -c .)" "1"
link 'garlmap://rule?q=title:lang'
sleep 4
check "the long song plays" "$(title)" "Lang"
adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
position() {
    adb shell dumpsys media_session | tr -d '\r' | grep -A25 "$app" | grep -oE 'position=[0-9]+' | head -1 | cut -d= -f2
}
bar=$(adb shell cat /sdcard/ui.xml | tr '>' '\n' | grep 'SeekBar' | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | head -1 | tr -c '0-9\n' ' ')
read -r x1 y1 x2 y2 <<< "$bar"; echo "balk: $bar"
before=$(position)
adb shell input swipe $((x1 + (x2 - x1) / 10)) $(((y1 + y2) / 2)) $((x1 + (x2 - x1) * 3 / 4)) $(((y1 + y2) / 2)) 600
sleep 2
after=$(position); echo "tijd: $before > $after"
check "the bar goes forward" "$([ "${after:-0}" -gt 100000 ] && echo yes)" "yes"
adb shell input swipe $((x1 + (x2 - x1) * 3 / 4)) $(((y1 + y2) / 2)) $((x1 + (x2 - x1) / 4)) $(((y1 + y2) / 2)) 600
sleep 2
after=$(position); echo "tijd: $after"
check "and back" "$([ "${after:-0}" -gt 20000 ] && [ "${after:-0}" -lt 90000 ] && echo yes)" "yes"
shot balk
adb logcat -d | grep -A25 "FATAL EXCEPTION" | head -60 && failed=1
exit $failed
