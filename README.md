<p align="center">
  <img src="docs/assets/icon.png" width="104" height="104" alt="DuoPods">
</p>
<h1 align="center">DuoPods</h1>
<p align="center">Zwei Paar AirPods an einem Mac oder Windows-PC. Jeder regelt seine eigene Lautstärke.</p>
<p align="center">
  <a href="https://toxicsheeplol.github.io/DuoPods/">Website und Vorschau</a> ·
  <a href="https://github.com/toxicsheeplol/DuoPods/releases/download/v1.6.0/DuoPods-Mac.zip"><strong>Mac herunterladen</strong></a> ·
  <a href="https://github.com/toxicsheeplol/DuoPods/releases/download/v1.6.0/DuoPods.exe"><strong>Windows herunterladen</strong></a>
</p>

<p align="center">
  <img src="Animation/Preview.gif" width="430" alt="Das Case öffnet sich und die AirPods drehen sich. Beim Zuklappen schließt sich der Deckel, dann blendet sich die Karte aus.">
  <br>
  <sub>Öffnen und Schließen in Version 1.6 mit Beispielwerten</sub>
</p>

## Loslegen

1. Lade [Version 1.6](https://github.com/toxicsheeplol/DuoPods/releases/tag/v1.6.0) für dein System. Entpacke die Mac-App oder starte die portable Windows-Datei.
2. Verbinde beide Paare über Bluetooth. Unter Windows muss das erste Paar als Standardausgabe eingestellt sein.
3. Öffne DuoPods in der Mac-Menüleiste oder im Windows-Infobereich. Wähle beide Ausgänge aus und prüfe die Lautstärken.
4. Klicke auf **Gemeinsam hören**. Im Menü kannst du jedes Paar getrennt regeln oder stummschalten.

| Plattform | Voraussetzungen | Signatur |
| --- | --- | --- |
| macOS | macOS 13 oder neuer, Apple Silicon oder Intel | Lokal signiert, nicht notarisiert |
| Windows | Windows 10 ab 1809 oder Windows 11, x64 | Unsigniert, Laufzeittest unter Windows steht aus |

Das System kann beim ersten Start eine Warnung anzeigen oder das Öffnen blockieren. [Anleitung und SHA-256-Prüfsummen](https://github.com/toxicsheeplol/DuoPods/releases/tag/v1.6.0) findest du im Release.

## Akkus auf einen Blick

Öffne das Ladecase mit mindestens einem eingesetzten AirPod neben dem Computer. Sobald DuoPods die Öffnung erkennt, klappt das Case auf dem Bildschirm auf. Die AirPods heben sich kurz an und drehen sich leicht. Für jedes Paar kann eine eigene Karte erscheinen.

**Neu in Version 1.6** · Wenn DuoPods das Zuklappen erkennt oder du auf **×** klickst, schließt sich der Deckel. Die Karte bleibt dabei gut lesbar und blendet sich anschließend sanft aus. Öffnest du das Case gleich wieder, setzt die Animation an der aktuellen Position an. Ohne Schließsignal blendet DuoPods die Karte nach acht Sekunden aus. Neue Akkumeldungen verlängern die Anzeigedauer nicht.

- **Links, rechts und Ladecase** haben jeweils einen Akkuring. Ein grüner Blitz kennzeichnet einen laufenden Ladevorgang. Ein Strich steht für einen fehlenden Wert, ≈ für eine Näherung.
- Über **… → Case-Pop-up anzeigen** kannst du die Animation jederzeit ansehen. **… → Pop-up beim Öffnen des Cases** schaltet die Automatik ein oder aus.
- Bei reduzierter Bewegung im Betriebssystem erscheint und verschwindet die Karte ohne Animation.
- Erlaube auf dem Mac den Bluetooth-Zugriff für die Deckelerkennung. Unter Windows ordnest du die Signale per Klick auf die Akkuringe zu. Eine Anzeige mit „In der Nähe“ kann auch zu einem fremden Case gehören.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/menu-dark.png">
    <img src="docs/assets/menu-light.png" width="325" alt="DuoPods-Menü mit zwei Lautstärkereglern und sechs Akkuringen.">
  </picture>
</p>

## Was beim Einsatz wichtig ist

Beide Paare müssen am Computer gleichzeitig als Audioausgänge verfügbar sein. Der zeitliche Versatz, die Wirkung von Gesten am Ohrhörer und die getrennte Regelung hängen von Modell und Treiber ab. Unter Windows können geschützte Inhalte bei der Weiterleitung stumm bleiben. Manche Systeme melden die Position des Deckels nur zeitweise.

Auf einem Mac mit Apple Silicon wurden das Menü, die Animation, zwei gleichzeitige Karten, die Sprachausgabe-Beschriftungen und Akkudaten eines Paars geprüft. Die Deckelerkennung beider Plattformen wurde mit simulierten Meldungen getestet. Tests mit einem echten Deckel, gemeinsames Hören mit zwei echten Paaren und ein Laufzeittest unter Windows stehen aus.

## Datenschutz und Entwicklung

Die App verarbeitet Audio- und Bluetooth-Daten lokal. Sie speichert keine Tonaufnahmen und benötigt kein Konto. Details zu den verfügbaren Systemdaten und Grenzen findest du in den [Entwicklerhinweisen](DEVELOPMENT.md).

- [App selbst bauen und testen](DEVELOPMENT.md)
- [3D-Modell und Animation mit Blender erzeugen](Animation/README.md)
- [Quellcode der Website](docs/)

DuoPods ist ein unabhängiges Projekt ohne Verbindung zu Apple.
