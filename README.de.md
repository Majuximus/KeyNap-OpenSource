# Input Pause für macOS

[![Status der macOS-Tests](https://github.com/Majuximus/KeyNap-OpenSource/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/Majuximus/KeyNap-OpenSource/actions/workflows/check.yml)

[English](README.md) · [Datenschutz](Docs/Datenschutz.md) · [Mitwirken](CONTRIBUTING.md) · [Sicherheit](SECURITY.md) · [GPLv3](LICENSE)

Unterbrich Eingaben über Tastatur, Maus und Trackpad, während der Bildschirm sichtbar bleibt. Mit demselben Kürzel gibst du die Eingaben wieder frei. Die App läuft lokal, kostenlos und ohne Konto, Zeitbeschränkung oder In-App-Käufe.

Dieses Repository baut **Input Pause**, die quelloffene Ausgabe von KeyNap. Die Eingabeverarbeitung, Freigaben und der Timer stammen aus der Original-App. Der eigene Name, das Symbol und die Sperranimation ermöglichen den Bau ohne die Originalgrafiken. Hier findest du den Code für die [Freigaben](InputPause/SystemKeyAccess.swift), den [Tastenfilter](InputPause/MediaKeys.swift) und das [Beenden der Sperre](InputPause/LockController.swift).

<img src="Docs/Menu-de.png" width="342" alt="Input Pause im dunklen Modus mit Tastenkürzel, Zeitwahl und erweiterter Sperre">

## Auf dem Mac bauen

Die App läuft ab macOS 14. Geprüft wurde der Quellcode mit Xcode 27.3 und Swift 6.4.4. Die App nutzt ausschließlich Systemframeworks. Öffne `InputPause.xcodeproj`, wähle **InputPause** und **My Mac** und starte die App. Für die Tests und einen lokalen Universal-Build führe im Projektordner diesen Befehl aus.

```sh
bash Scripts/check.sh
```

Das Skript prüft die lokale Signatur, beide Prozessorarchitekturen und die enthaltenen Ressourcen. Die App liegt in `build/DerivedData/Build/Products/Release/Input Pause.app`. Sie ist für den lokalen Einsatz ad hoc signiert. Verwende für eine eigene Veröffentlichung eine eigene Kennung und Signatur. Passe bei einer neuen Kennung auch die Prüfungen im Skript und in den Tests an.

## Erste Schritte

1. Öffne Input Pause. Prüfe, ob das Tastenkürzel verfügbar ist. Voreingestellt ist **Control + Shift + Esc**.
2. Wähle zum ersten Test **Entsperren → 1 Min.** Drücke das Kürzel zum Sperren und noch einmal zum Entsperren.
3. Für den Autostart aktiviere unter dem Zahnrad **Bei Anmeldung starten**. Mit **Minimiert starten** bleibt nur das Symbol in der Menüleiste sichtbar. Ein erneuter Doppelklick auf die laufende App im Finder öffnet das Fenster.

Beim ersten Start bittet die App um die Freigabe für die **Erweiterte Sperre**. Lehnst du ab, funktioniert die Standardsperre weiterhin. Lautstärke, Helligkeit, Wiedergabe und einige Kürzel können dann bedienbar bleiben. Die Warnung zeigt den Weg zur Freigabe. Zum Verzicht auf die Freigabe klicke auf **Erweiterte Sperre · Zugriff fehlt** und wähle **Nur Standardsperre verwenden**. Belegt eine andere Ausgabe das Kürzel, beende sie oder wähle ein anderes Kürzel.

Bei Fokusverlust oder Ruhezustand endet die Sperre. Bestimmte Systemgesten, Touch ID und die Ein/Aus-Taste können weiter funktionieren. Zum Schutz deiner Sitzung nutze die macOS-Bildschirmsperre. Beaufsichtige Kinder auch bei aktiver Eingabesperre.

## Weiterverwendung

Input Pause einschließlich des violetten Schlosses steht unter der [GNU General Public License, ausschließlich Version 3](LICENSE) (`GPL-3.0-only`). Du darfst das Programm verändern, weitergeben und verkaufen. Wenn du eine kompilierte App weitergibst, musst du den Empfängern den zugehörigen Quellcode nach den Bedingungen der GPL zugänglich machen. Bewahre die [ursprünglichen Hinweise](NOTICE) für die übernommenen MIT-Anteile.

Mit `swift Scripts/generate_icon.swift` erzeugst du die Symbole und mit `python3 Scripts/generate_sounds.py` die Töne. Für die ursprünglichen Namen, das Häschen und die Logos gilt der [Markenhinweis](BRANDING.md).
