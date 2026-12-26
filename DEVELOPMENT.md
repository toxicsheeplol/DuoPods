# DuoPods 1.6 bauen und testen

Zwei Audioausgänge, zwei Gerätepegel und je drei Akkuanzeigen. Ein grüner Blitz erscheint genau bei den Akkus, für die das System einen Ladevorgang meldet. Die Bedienung ist in der beiliegenden Anleitung beschrieben.

## Case-Pop-up

Öffne das Ladecase mit mindestens einem eingesetzten AirPod neben dem Computer. Bei einem erkannten Öffnen zeigt DuoPods eine Karte mit den verfügbaren Akkuständen von links, rechts und Case. Wenn der Deckel als geschlossen gemeldet wird oder du auf × klickst, klappt das Case in 0,6 Sekunden zu. Anschließend sinkt die Karte um acht Punkte auf dem Mac bzw. acht logische Pixel unter Windows und blendet sich in 0,26 Sekunden aus. Während einer laufenden Öffnung richtet sich die Dauer nach der aktuellen Position des Deckels und der Ohrhörer. Öffnest du das Case in dieser Zeit erneut, setzt die Bewegung dort wieder an.

Bleibt die Schließmeldung aus, blendet DuoPods die Karte nach acht Sekunden aus. Der Deckel bleibt dabei offen. Beide Karten reagieren unabhängig voneinander. Neue Akkustände ändern weder die Animation noch den Timer.

- „… → Case-Pop-up anzeigen“ zeigt verfügbare Messwerte. Fehlende Werte erscheinen als Strich. Ein ≈ kennzeichnet ein Bluetooth-Ergebnis in Zehnerschritten.
- „… → Pop-up beim Öffnen des Cases“ steuert die automatische Erkennung. Die Automatik ist standardmäßig eingeschaltet. Die App speichert die Einstellung unter macOS in `UserDefaults` und unter Windows in `HKCU\Software\DuoPods`.
- Die App wertet lokal den [Deckelzustand im Bluetooth-Signal](https://mrtz.app/work/poddeck/) und den [Öffnungszähler](https://github.com/furiousMAC/continuity/blob/master/messages/proximity_pairing.md) aus. Im Herstellerfeld ohne Firmen-ID enthält Byte 8 das Schließbit 0x08 und die unteren drei Bits des Zählers. Ohne Hinweis auf einen AirPod im Case wird der Deckelstatus ignoriert. Wiederholungen, ungültige Pakete und unmittelbar nach dem Start empfangene Ausgangswerte lösen keine zusätzliche Karte aus.
- Die Erkennung setzt ein vom System bereitgestelltes Signal voraus und kann durch den Adapter, das Betriebssystem oder die Firmware eingeschränkt sein. Eine Öffnung oder das Schließen kann unbemerkt bleiben. Am Mac gibt es zusätzlich einen Auslöser über die Stromversorgungsdaten. Er kann die Karte verzögert oder bei einer erneuten Meldung des Cases anzeigen.
- Die [3D-Animation](Animation/README.md) öffnet und schließt den Deckel und dreht die beiden Ohrhörer beim Öffnen. Bei reduzierter Bewegung erscheint das offene Case als Standbild und die Karte verschwindet ohne Übergang. Beide Plattformen zeichnen den Gerätenamen und die Messwerte separat.

## macOS ab 13

Apple Command Line Tools mit Swift 5.9 oder neuer und macOS-SDK verwenden. Im entpackten Hauptordner ausführen.

```sh
./build-mac.sh
```

Die lokal signierte App für Apple Silicon und Intel liegt in `build/DuoPods.app`. Das Skript erzeugt die Symbole und die Grafik der Kopfhörer mit `Icons.swift` aus `Artwork/AirPodsPro.png`. Der Prompt für das integrierte ImageGen-Werkzeug steht in `Artwork/README.md`. Zum Aktualisieren der Windows-Grafik nach dem Build die Dateien `build/DuoPods.ico` und `build/Earbuds.png` nach `Windows/` kopieren. Die Ansicht folgt dem Erscheinungsbild von macOS. Für eine Veröffentlichung sind eine eigene Signierung und eine Notarisierung nötig.

- `macOS/App.swift` verwaltet das Symbol und das ausklappbare Menü.
- `macOS/Audio.swift` verwendet eine öffentliche Core-Audio-Mehrfachausgabe mit zwei Untergeräten und Driftausgleich auf dem zweiten Gerät. Die App merkt sich die vorherige Standardausgabe. Eine inzwischen manuell gewählte Ausgabe bleibt erhalten. Die App ändert weder die Mikrofonwahl noch die separate Ausgabe für Systemhinweise.
- `macOS/Mixer.swift` liest die Hardwarepegel aus und schreibt sie auf das jeweilige Einzelgerät. Die optionale IOBluetooth-Funktion versucht eine Verbindung zu bereits gekoppelten Kopfhörern. Eine Bluetooth-Basisverbindung allein garantiert kein aktives Audioprofil.
- `macOS/Battery.swift` liest die im [Bluetooth-Systembericht](https://halo-mac.com/guides/airpods-battery-mac/) verfügbaren Einzelwerte. Die Zuordnung erfolgt nach Geräteadresse oder eindeutigem Namen. Widersprüchliche oder mehrdeutige Zuordnungen bleiben leer. Der Aufruf erfolgt auf einer Hintergrundwarteschlange mit Zeitlimit und nur bei sichtbarem Menü.
- `macOS/AccessoryPower.swift` liest den [Ladestatus](https://developer.apple.com/documentation/iokit/kiopsischargingkey) pro Komponente, einschließlich der Einzelwerte in [„Combined Parts“](https://github.com/apple-oss-distributions/IOKitUser/blob/main/ps.subproj/IOPSKeysPrivate.h). Die dafür benötigte [IOKit-Zubehörabfrage](https://github.com/apple-oss-distributions/IOKitUser/blob/main/ps.subproj/IOPowerSourcesPrivate.h) gehört zum privaten Teil von IOKit. DuoPods prüft zur Laufzeit, ob sie verfügbar ist. Fehlt sie, bleiben im Menü die vom Bluetooth-Bericht gelieferten Prozentwerte ohne Blitz verfügbar. Für eine Veröffentlichung im Mac App Store müsste diese private Funktion ersetzt werden.
- Im geöffneten Menü wird der Ladevorgang etwa alle zwei Sekunden aktualisiert. Der umfassendere Bluetooth-Bericht wird nur für verbundene Ausgänge etwa alle zwölf Sekunden abgefragt. Ein Eintrag ohne Audioverbindung bleibt ausschließlich eine Akkuanzeige. Weder der Ladezustand eines anderen Akkus noch ein hoher Prozentwert gelten als Lademeldung.
- `macOS/Panel.swift` enthält die deutschsprachige SwiftUI-Oberfläche.
- `macOS/CaseMonitor.swift` startet bei aktivierter Automatik den [CoreBluetooth-Scan](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/scanforperipherals(withservices:options:)). Dafür kann macOS beim Start um Bluetooth-Zugriff bitten. Der Scan fordert keine neue Kopplung an. Daneben wertet die App lokale Zubehörmeldungen aus und prüft die kleinen IOKit-Datensätze etwa alle drei Sekunden. Sie ruft dafür keinen vollständigen Systembericht ab. Bei Ruhezustand und beim Abschalten der Automatik endet die Überwachung.
- `macOS/CaseDetection.swift` verarbeitet Funk- und Systemmeldungen gemeinsam. Für die Zuordnung dienen lokale Gerätekennungen, eindeutige Namen oder mindestens zwei konsistente Akkustände mit nur einem passenden Kandidaten. Letzteres ist eine Schätzung. Eindeutige Gerätenamen erleichtern die Zuordnung. Exakte Systemwerte haben Vorrang. Ein neu gemeldeter Case-Wert oder die Rückkehr beider Einzelwerte bei sichtbarem Ladecase kann die Karte auch ohne Deckelmeldung auslösen.
- `macOS/CaseMotion.swift`, `macOS/CaseCard.swift` und `macOS/CaseWindows.swift` stellen das Pop-up mit SwiftUI in einem nicht aktivierenden NSPanel dar. VoiceOver kann Bezeichnung, Ladestatus und fehlende Werte einzeln auslesen. Die Karte berücksichtigt die Systemeinstellungen zum Reduzieren von Bewegung und Transparenz.

### Tests

```sh
mkdir -p build
cp Windows/Earbuds.png Artwork/OpenCase.png Artwork/CaseMotion.png Artwork/CaseClose.png build/
swiftc macOS/{Audio,Battery,AccessoryPower,Mixer,Panel,CaseMotion,CaseCard,CaseDetection,CaseWindows,CaseMonitor}.swift Tests/MacTests.swift -o build/tests
swiftc macOS/{Audio,Battery,AccessoryPower,Mixer,Panel,CaseMotion,CaseCard,CaseDetection,CaseWindows,CaseMonitor}.swift Tests/Accessibility.swift -o build/ax-test
swiftc macOS/{Audio,Battery,AccessoryPower,CaseMotion,CaseCard,CaseDetection,CaseWindows,CaseMonitor}.swift Tests/CaseTests.swift -o build/case-test
cd build
./case-test
./case-test --ui
./case-test --live
./ax-test
./tests
./tests --preview
./tests --hardware
```

Die Shell-Beispiele verwenden zsh oder bash. Der Case-Test prüft alle 126 Bilder, die Übergänge an jeder Einzelposition, die Übereinstimmung der Endbilder, das Teilen der Bilddaten, Meldungen, Deckelwechsel, Reaktivierung, unterschiedliche Quellen und die manuelle Anzeige. `--ui` speist simulierte Bluetooth-Daten in die Erkennung ein, öffnet zwei echte Testfenster und prüft Fokus, Schließen, gleichzeitige Karten, erneutes Öffnen während der Schließbewegung und während des Ausblendens sowie die aktuelle Audioausgabe. `--live` ruft die Karte mit den aktuell vom System gelieferten Werten auf und prüft den Timer über acht Sekunden. Beide Aufrufe ändern keine Kopplung und erteilen keine Berechtigungen. Der Test für Barrierefreiheit prüft die Angaben im Menü und im Pop-up mit Testdaten. Die übrigen Tests umfassen alle 64 Ladekombinationen der beiden Paare, das Abziehen, fehlende oder widersprüchliche Daten, die Zuordnung von Ladecases und verspätete Antworten. Der letzte Aufruf prüft die lokal verfügbaren Ausgänge und eine private Mehrfachausgabe mit einem echten Ausgang. Er setzt keinen Standard und spielt nichts ab. Für einen kurzen Starttest mit automatischem Schließen beim Kompilieren der Mac-App zusätzlich `-D SMOKETEST` setzen.

## Windows x64

Die portable Windows-App verwendet C++17 und Windows-Systembibliotheken. Zum Bauen mit Zig 0.14.1 im PATH die Datei `Windows/build.cmd` ausführen. Die EXE entsteht im selben Ordner. Alternativ unter einem anderen Betriebssystem mit Zig für das Ziel `x86_64-windows-gnu` kompilieren. Die Ressource `DuoPods.rc` bindet das Symbol, `Earbuds.png`, `../Artwork/OpenCase.png` sowie `../Artwork/CaseMotion.png` und `../Artwork/CaseClose.png` ein. Für die Farben liest DuoPods die Windows-Einstellung für den App-Modus aus.

- `Windows/DuoPods.cpp` zeichnet das Menü, verwaltet das Infobereichssymbol und beobachtet die aktiven Geräte. Die erste Auswahl muss mit dem Standardausgang von Windows übereinstimmen.
- `Windows/Audio.hpp` leitet bei aktivem Teilen den Ton anderer Prozesse über WASAPI an das zweite Gerät weiter. Der eigene Prozess ist ausgeschlossen. Ist dieser Modus nicht verfügbar, verwendet die App den Loopback des ersten Geräts. Die Regler bedienen jeweils IAudioEndpointVolume.
- `Windows/Watcher.hpp` empfängt bei aktiver Automatik auch mit geschlossenem Menü passiv [Bluetooth-LE-Meldungen über WinRT](https://learn.microsoft.com/en-us/windows/apps/develop/devices-sensors/ble-beacon). Bei ausgeschalteter Automatik läuft die Suche nur im sichtbaren Menü mit ausgewähltem Ausgang oder nach manueller Akkuwahl. Die x64-Schnittstellen sind auf die verwendeten Methoden begrenzt, damit der Build ohne C++/WinRT-Projektionen auskommt.
- `Windows/Battery.hpp` liest nur die öffentlichen [Modell-, Akku- und Ladefelder](https://mrtz.app/work/poddeck/) von Apple-Meldungen des Typs 0x07 mit Länge 0x19. Der Wert 0 bedeutet 0 %, 0xF bedeutet unbekannt. Das obere Halbbyte von Byte 7 liefert die drei Ladebits. Die Zuordnung für links und rechts folgt dem sendenden Ohrhörer. Bei fehlendem Messwert erscheint kein Blitz. Das Signal ist über einen Klick auf die Ringe manuell einem Endpunkt zuzuordnen. Kein automatischer Wechsel auf ein anderes Gerät desselben Modells. Die Zuordnung bleibt im Arbeitsspeicher. Wenn ein Paar ins Case wechselt, kann sein zuletzt zugeordnetes Signal in einer freien Zeile sichtbar bleiben. Eine reine Akkuwahl ohne aktives Audiogerät wird beim Belegen der Zeile verworfen. Ein Wechsel der Bluetooth-Kennung, Geräteauswahl oder ein Neustart kann eine erneute Zuordnung erfordern. Ohne frische Meldung verfallen die Werte nach 30 Sekunden.
- `Windows/CaseDetection.hpp` bewertet die Aktualität der Meldung und die Zuordnung. Der Empfänger hält bis zu 48 Deckelmeldungen in Reihenfolge vor und fasst Wiederholungen zusammen. Sobald die erste Meldung eintrifft, benachrichtigt er den Fensterthread. So bleibt ein kurzer Wechsel zwischen Schließen und Öffnen auch zwischen zwei Timer-Aufrufen erkennbar. `Windows/CaseMotion.hpp` wählt das Einzelbild anhand der verstrichenen Zeit. `Windows/CasePopup.hpp` zeigt bis zu zwei Fenster mit GDI+ an. Die Fenster übernehmen keinen Tastaturfokus. Die Anzeige folgt der Systemeinstellung für Animationen.
- Nur eine manuell bestätigte Bluetooth-Kennung erhält den zugeordneten Namen. Bei einem sehr starken, unbestätigten Signal ab −58 dBm muss der Modelltyp für eine Zuordnung bekannt sein oder die AirPods-Familie zu einem aktiven oder [bereits gekoppelten Gerät](https://learn.microsoft.com/en-us/windows/win32/api/bluetoothapis/nf-bluetoothapis-bluetoothfindfirstdevice) passen. Die Karte trägt dann den Zusatz „In der Nähe“. Das kann auch ein fremdes Case sein. Die gespeicherte Zuordnung im Menü bleibt unverändert.
- `Windows/FrameQueue.hpp` begrenzt den Puffer für die zweite Ausgabe. Die ältesten Daten werden bei einem Überlauf verworfen. Windows übernimmt bei Bedarf die Formatkonvertierung.

Die Puffer-, Case- und Akkutests laufen mit einem C++17-Compiler auf beiden Plattformen. Der Akkutest prüft 131.072 Kombinationen aus den Ladebits, beiden Senderichtungen und den drei Kapazitätswerten sowie Zuordnung und Ablauf der Messwerte.

```sh
clang++ -std=c++17 -O2 Tests/Frames.cpp -o frames
./frames
clang++ -std=c++17 -O2 Tests/Battery.cpp -o battery-test
./battery-test
clang++ -std=c++17 -O2 Tests/CaseTests.cpp -o case-test-windows
./case-test-windows
```

## Prüfung mit zwei realen Paaren

1. Beide einzeln bei niedriger Lautstärke auf Funktion prüfen. Dann beide per Bluetooth verbinden.
2. Unter Windows Paar 1 als Standard setzen. In der abspielenden Anwendung den Systemstandard verwenden.
3. In DuoPods die beiden Geräte wählen und gemeinsam hören. Eigene lokale Audiodatei abspielen.
4. Beide Regler und die Stummschaltungen einzeln prüfen. Eine unterstützte Geste am jeweiligen Kopfhörer ausprobieren. Auch bei längerem Hören auf Versatz achten.
5. Beide Cases nacheinander öffnen. Unter Windows die Akkuringe anklicken und jedes Signal genau einmal zuordnen. Links, rechts und Case mit den vom Gerät gemeldeten Werten vergleichen. Am Mac bei Bedarf über „…“ aktualisieren. Fehlende Werte müssen einzeln als Strich erscheinen. Unter Windows die Rundung auf Zehnerschritte berücksichtigen.
6. Einen AirPod ins Case legen und den anderen herausnehmen. Nach dem Wechseln der Seiten und beim Laden des Case prüfen, ob nur die jeweils vom System als ladend gemeldeten Komponenten einen Blitz zeigen. Das Kabel abziehen und die Aktualisierung prüfen.
7. Bei geschlossenem Menü das erste Case mit eingesetzten AirPods öffnen. Die Karte und die ausbleibende Fokusänderung prüfen. Nach dem Klick auf × darf eine Wiederholung derselben Meldung die Karte nicht erneut öffnen. Das Case schließen und den Deckel bis zum Einrasten beobachten. Erst danach darf die Karte verblassen. Bei einem zweiten Versuch während des Zuklappens gleich wieder öffnen. Die Karte muss sichtbar bleiben. Das zweite Case öffnen und nur das erste schließen. Den Timer für beide Karten einzeln prüfen. Während der Drehung ein Update der Akkus abwarten. Neue Werte dürfen die Bewegung nicht neu starten. Bei reduzierter Bewegung prüfen, dass das offene Case direkt erscheint. Danach die Automatik abschalten, den manuellen Aufruf testen und die Automatik wieder einschalten.
8. Ein Paar trennen. Prüfen, ob der geteilte Modus endet. Nach dem Wiederverbinden erneut starten und geordnet beenden. Am Mac die Wiederherstellung der vorherigen Ausgabe prüfen.

Ohne zwei Bluetooth-Ausgänge lässt sich der tatsächliche Höreindruck nicht verifizieren. Die Deckelmeldungen wurden für beide Plattformen simuliert. Auf dem Mac wurde die Karte zusätzlich mit einem echten Systembericht geprüft. Ein Test durch physisches Öffnen des Cases steht aus. Der Windows-Build wurde auf einem Mac erstellt und unter Windows noch nicht gestartet.
