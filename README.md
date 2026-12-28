# Garlmap Mobile

De regels en shuffle van [Garlmap](https://github.com/Jelmerro/Garlmap) op je iPhone, met je Apple Music-bibliotheek. De Muziek-app speelt af, dus het geluid gaat door als je Garlmap sluit.

## Installeren

1. Open op je iPhone de nieuwste versie bij **Releases** en download `Garlmap.ipa`.
2. Open AltStore, ga naar **My Apps**, tik op **+** en kies het bestand.

## Wat het kan

- **Zoekregels** zoals `artist:queen date:1970-1985 order=shuffle limit=50`, met dezelfde schrijfwijze als Garlmap.
- **Lijst** met regels: speel nu, hierna of achteraan.
- **Terugvalregel** voor als de lijst op is, standaard `order=shuffle`.
- **Shuffle** zonder herhaling tot alles geweest is, met dezelfde artiest minstens 8 nummers uit elkaar.
- **Songteksten** via [LRCLIB](https://lrclib.net), meelopend als er tijden bij staan.
- **Stop na dit nummer**.
- **Links** voor de app Opdrachten: `garlmap://mix` en `garlmap://rule?q=artist:queen`.

## Beperkingen

Muziek krijgt 200 nummers tegelijk. Garlmap vult dat aan zolang de app open is.

## Bouwen

GitHub test en bouwt de app bij elke wijziging. Op een Mac met Xcode kan het ook met `./build.sh test` en `./build.sh device`.

Vrije software onder de GPL, versie 3 of later. Geen officiële app van Garlmap of Apple.
