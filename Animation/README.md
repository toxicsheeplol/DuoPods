# Animation des Ladecases

Das Modell und die Bewegung entstehen in [render.py](render.py). Benötigt werden Blender 5.2.6 LTS als Python-Modul und für das Verpacken Swift mit Core Graphics unter macOS. Die gerenderten Dateien liegen bereits in [Artwork](../Artwork/). Für den normalen App-Build und für die Wiedergabe werden Blender und Python nicht benötigt.

## Aus dem Projektordner neu rendern

```sh
mkdir -p build/frames
python3.13 -m venv build/renderer
build/renderer/bin/python -m pip install bpy==5.2.6
build/renderer/bin/python Animation/render.py --out build/frames
swiftc -O Animation/pack.swift -o build/pack
build/pack build/frames Artwork
```

Der Standardlauf verwendet 48 Samples pro Bild. Die Option `--metal` aktiviert auf einem geeigneten Mac die GPU. `--skip` überspringt vorhandene Dateien. Mit `--frames 0 19 49 89` lassen sich vier Kontrollbilder rendern. Mit `--scene` schreibt das Skript zusätzlich die editierbare Blender-Szene ins Ausgabeverzeichnis.

## Wiedergabe

Der Deckel dreht sich um die rückseitige Scharnierachse. Nach dem Aufklappen heben sich die AirPods um etwa fünf Millimeter, drehen sich leicht versetzt in entgegengesetzte Richtungen und setzen sich wieder ins Case. Die Perspektive schwenkt dabei zur Vorderseite. Die Animation besteht aus 90 Bildern bei 60 Bildern pro Sekunde.

`pack.swift` reduziert die Einzelbilder auf jeweils 300 × 300 Pixel und kontrolliert den transparenten Rand. Das gemeinsame Bild `CaseMotion.png` ist 3000 × 2700 Pixel groß. Die Reihenfolge läuft zeilenweise von links oben nach rechts unten. Das letzte Bild wird als `OpenCase.png` gespeichert.

Die Programme [für macOS](../macOS/CaseMotion.swift) und [für Windows](../Windows/CaseMotion.hpp) bestimmen den Bildindex aus der verstrichenen Zeit. Bei reduzierter Bewegung kommt nur das Standbild zum Einsatz. Die Akkumeldungen beeinflussen den Zeitablauf nicht. Die Karten teilen sich den Bildspeicher. Nach der Bewegung kann er freigegeben werden.

![Animation mit Beispielwerten](Preview.gif)

Die Website nutzt eine kleinere WebP-Fassung derselben Bildfolge. Nach einer Änderung des Modells können diese Dateien mit FFmpeg aktualisiert werden.

```sh
ffmpeg -y -i Artwork/CaseMotion.png -frames:v 1 -c:v libwebp -compression_level 6 -quality 91 docs/assets/case-sequence.webp
cp Artwork/OpenCase.png docs/assets/case.png
```
