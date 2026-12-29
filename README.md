# Garlmap Mobile

De regels en shuffle van [Garlmap](https://github.com/Jelmerro/Garlmap) op je telefoon.

| | iPhone | Android |
|---|---|---|
| Muziek | Je Apple Music-bibliotheek of een afspeellijst | Muziekbestanden op het toestel, alles of één map |
| Afspelen | Via de Muziek-app, 200 nummers vooruit | Door Garlmap zelf, naadloos |

## Installeren

Download de nieuwste versie bij **Releases**.

- **iPhone:** open AltStore, ga naar **My Apps**, tik op **+** en kies `Garlmap.ipa`.
- **iPhone met Xcode:** zie hieronder.
- **Android:** open `Garlmap.apk` en sta installeren uit deze bron toe. Android 10 of nieuwer.

## Wat het kan

- **Zoekregels** zoals `artist:queen date:1970-1985 order=shuffle limit=50`, met dezelfde schrijfwijze als Garlmap.
- **Lijst** met wat hierna komt en wat er eerder speelde. Een regel speelt nu, hierna of achteraan.
- **Terugvalregel** voor als de lijst op is, standaard `order=shuffle`.
- **Shuffle** zonder herhaling tot alles geweest is, met dezelfde artiest minstens 8 nummers uit elkaar.
- **Songteksten** via [LRCLIB](https://lrclib.net), meelopend als er tijden bij staan.
- **Stop na dit nummer**.
- **Links** voor bijvoorbeeld Opdrachten: `garlmap://mix` en `garlmap://rule?q=artist:queen`.

## Op je iPhone zetten met Xcode

Een gratis Apple-account is genoeg. De nieuwste Xcode draait alleen op Macs met Apple-chip.

1. Open Xcode en log in bij **Settings > Apple Accounts**. Installeer ook het onderdeel **iOS** als Xcode daarom vraagt.
2. Haal het project op en open het: `git clone https://github.com/NeoGeneticAlex/Garlmap-Mobile.git ~/Garlmap-Mobile && open ~/Garlmap-Mobile/Garlmap.xcodeproj`
3. Klik links op **Garlmap**, open **Signing & Capabilities** en kies bij **Team** je eigen naam.
4. Sluit je iPhone aan, kies hem bovenin en klik op de afspeelknop.

### Automatisch vernieuwen

Met een gratis account verloopt de app na 7 dagen. `./vernieuw.sh aan` laat je Mac elk uur kijken of de app ouder is dan 3 dagen, en zet hem dan via wifi opnieuw op je iPhone. `./vernieuw.sh nu` doet het meteen, `./vernieuw.sh uit` stopt ermee. Het verslag staat in `~/Library/Logs/garlmap-vernieuw.log`.

## Eigen sleutel voor Android

De APK is ondertekend met de openbare testsleutel in deze repository. Zet voor een eigen sleutel `SIGNING_KEY` (de keystore in base64, met alias `garlmap`) en `SIGNING_PASSWORD` bij de secrets van GitHub Actions. Daarna moet je de app één keer opnieuw installeren.

## Bouwen

GitHub test en bouwt beide apps bij elke wijziging. Zelf bouwen kan met `./build.sh device` op een Mac met Xcode, of met `gradle assembleRelease` in de map `android`.

Vrije software onder de GPL, versie 3 of later. Het icoon is van Garlmap, van Jelmer van Arnhem. Geen officiële app van Garlmap of Apple.
