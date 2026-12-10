# Presenter

Presenter macht aus Geräten, die sowieso herumliegen, eine Fernbedienung für Präsentationen. Es ist eine kleine Menüleisten-App für macOS: AirPods oder andere Bluetooth-Kopfhörer, eine Maus, eine Tastatur, ein Gamepad oder ein Selfie-Auslöser blättern damit in PowerPoint, Keynote oder jeder anderen App, die auf Tasten reagiert.

## Was es kann

- **Kopfhörer:** Ein Druck auf den AirPods-Stiel blättert vor. Im Modus „Mit stillem Ton“ kommen auch Doppel- und Dreifachdruck an.
- **Belegung:** 1×, 2× und 3× Drücken lassen sich frei belegen: vor, zurück, Bildschirm schwarz oder weiß, Präsentation starten oder beenden, oder ein eigenes Tastenkürzel.
- **Andere Geräte anlernen:** Eine Taste wählen und am Gerät drücken. Ab dann blättert genau diese Taste an genau diesem Gerät.
- **Gesendete Tasten:** Bild ↓/↑, Pfeiltasten oder Leertaste/Rücktaste.
- Menüleisten-Symbol (rotes P = aktiv), Anzeige der verbundenen Kopfhörer, letzter Befehl mit hochzählender Zeit, Autostart beim Anmelden.

## Wie es funktioniert

Bluetooth-Kopfhörer schicken beim Drücken keine Tasten, sondern Medienbefehle (Play/Pause, Nächster Titel, Vorheriger Titel). macOS gibt diese Befehle an die App weiter, die gerade als Wiedergabe gilt. Presenter meldet sich deshalb als Wiedergabe-App an, nimmt die Befehle an und schickt stattdessen eine Taste an die Präsentation.

Die AirPods senden „Nächster Titel“ (Doppeldruck) nur, wenn gerade Ton bei ihnen ankommt. Im Modus **„Mit stillem Ton“** spielt Presenter deshalb unhörbare Stille direkt auf die AirPods, auch wenn der Mac-Ton auf den Lautsprechern bleibt. Derselbe Modus sorgt dafür, dass die Befehle bei Presenter landen und nicht bei Spotify oder einer anderen Musik-App. Im Modus **„Einfach“** spielt Presenter nichts ab und kommt nur der einfache Druck an.

### Warum ein „Ton“ läuft

Im Modus „Mit stillem Ton“ spielt Presenter ununterbrochen Stille ab, also Audio, das nur aus Nullen besteht. Zu hören ist nichts. Der Ton hat zwei Aufgaben:

1. **Doppel- und Dreifachdruck:** Die AirPods melden einen Doppeldruck nur dann als „Nächster Titel“, wenn gerade Ton bei ihnen ankommt. Ohne die Stille kommt bei jedem Druck nur „Play“ an.
2. **Vorrang vor Musik-Apps:** macOS schickt die Kopfhörerbefehle an die App, die zuletzt abgespielt hat. Weil Presenter selbst „spielt“, landen die Befehle dort und nicht bei Spotify.

Deshalb zeigt macOS Presenter in der Mediensteuerung als laufende Wiedergabe an.

Der Ton ist sofort aus, sobald du Presenter **deaktivierst** (Menüleiste → „Aktiv“ ausschalten), in den Modus **„Einfach“** wechselst oder die App **beendest**. Presenter gibt das Audiogerät dann vollständig frei, und die Kopfhörer steuern wieder ganz normal deine Musik.

## Voraussetzungen

- macOS 13 oder neuer
- Xcode-Befehlszeilenwerkzeuge (`xcode-select --install`)

## Bauen und installieren

```bash
./build.sh install
```

Das baut `build/Presenter.app`, führt einen kurzen Selbsttest aus, kopiert die App nach `~/Applications` und startet sie. Nur bauen: `./build.sh`.

Ohne weitere Angabe wird die App ad hoc signiert. macOS fragt dann nach jedem neuen Build erneut nach den Freigaben. Wer das vermeiden will, legt im Schlüsselbund ein eigenes Zertifikat zur Codesignierung an und baut mit:

```bash
SIGN_ID="Name des Zertifikats" ./build.sh install
```

Das App-Icon (`AppIcon.icns`) wird mit `icon.swift` gezeichnet.

## Freigaben

- **Bedienungshilfen:** nötig, damit Presenter Tasten an die Präsentation schicken darf.
- **Eingabeüberwachung:** nur nötig, wenn du Maus, Tastatur oder Gamepad anlernst.

Das Einstellungsfenster (Menüleiste → Einstellungen …) zeigt, ob beide Freigaben erteilt sind, und führt direkt zur richtigen Stelle in den Systemeinstellungen.

## Grenzen

- Bei AirPods sind Doppel- und Dreifachdruck nur im Modus „Mit stillem Ton“ verfügbar. Während Presenter aktiv ist, erscheint es deshalb in der Mediensteuerung als „spielt“.
- Startet eine Musik-App neu, kann sie die Kopfhörerbefehle kurz übernehmen. Presenter holt sie sich alle 5 Sekunden zurück.
- Beim Anlernen wird die eingebaute Mac-Tastatur ignoriert, ebenso die linke Maustaste. Angelernte Tasten behalten zusätzlich ihre normale Funktion.
- Von welchem Kopfhörer ein Medienbefehl kommt, verrät macOS nicht. Sind mehrere verbunden, gilt die Belegung für alle.

## Lizenz

MIT, siehe [LICENSE](LICENSE).
