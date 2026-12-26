# Ladecase und AirPods im Pop-up

Seit DuoPods 1.5 stammen die Einzelbilder und das Standbild aus dem 3D-Modell in [render.py](../Animation/render.py). Das Gehäuse, die Scharniere, die beiden AirPods und ihre Silikonaufsätze sind eigene Geometrien. Blender berechnet Perspektive, Beleuchtung und Reflexionen für jedes Bild.

- `CaseMotion.png` enthält 90 transparente Einzelbilder in zehn Spalten und neun Zeilen.
- `CaseClose.png` enthält seit Version 1.6 die 36 Bilder des Zuklappens in sechs Spalten und sechs Zeilen. Der erste und der letzte Zustand stimmen pixelgenau mit den entsprechenden Bildern der Öffnung überein.
- `OpenCase.png` ist das letzte Bild der Öffnung. Es dient zugleich als Ansicht bei reduzierter Bewegung.
- Den Namen, die Prozentwerte und die Ladesymbole zeichnet die jeweilige App separat.

Die [Anleitung zur Animation](../Animation/README.md) beschreibt den Ablauf und die verwendeten Werkzeuge.
