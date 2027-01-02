# ForgeGlance

Desktop-Widget für Windows, das die eigene Contribution-Heatmap aus [Gitea](https://about.gitea.com/) oder
[Forgejo](https://forgejo.org/) anzeigt.

ForgeGlance hieß bis Version 1.1.5 WidgetTea. Eine installierte alte Fassung aktualisiert sich selbst; Einstellungen, Token,
Autostart und Installationsordner bleiben. Intern heißen EXE, Datenordner und Registry-Einträge deshalb weiter `WidgetTea`.

![Screenshot](screenshot.png)

- liegt auf Desktop-Ebene (unter allen Fenstern, bleibt bei Win+D sichtbar), nicht in Taskleiste/Alt-Tab
- Abgleich nur, wenn der Server erreichbar ist – sonst letzter Stand aus dem Cache („Offline – Stand …“)
- Abgleich alle paar Minuten, zusätzlich nach Netzwerkwechsel und Aufwachen aus dem Standby
- Tray-Icon: Aktualisieren, Position fixieren, Autostart, Einstellungen (Doppelklick), Updates
- aktualisiert sich selbst über die [Releases](https://github.com/Celestial0579/WidgetTea/releases)

## Installation

`ForgeGlance-<version>-setup.exe` aus den [Releases](https://github.com/Celestial0579/WidgetTea/releases/latest) laden und ausführen.
Installiert wird nur für das eigene Benutzerkonto (`%LOCALAPPDATA%\Programs\ForgeGlance`), ohne Adminrechte.
Das ist der unter Windows übliche Ort für Programme, die nur für ein Konto installiert werden; `C:\Program Files` bleibt
Programmen für alle Konten vorbehalten und bräuchte Adminrechte. Einen eigenen Ordner direkt unter `C:\` legt das Setup nie
von selbst an. Wählt man im Assistenten einen Ordner außerhalb des eigenen Profils, fragt es nach und beschränkt dessen
Rechte auf das eigene Konto. Den Ordner darüber muss es dann schon geben; gehört er oder einer weiter oben einem anderen
Konto, oder darf ein anderes Konto ihn umbenennen, darin löschen oder seine Rechte ändern, lehnt das Setup ihn ab.
Trifft das beim Selbst-Update eine bestehende Installation, sagt das Setup das, schaltet automatische Updates aus und
lässt die bisherige Version weiterlaufen; neu installiert wird dann am besten am vorgeschlagenen Ort im Profil.
In der Registry schreibt das Setup nur unter `HKCU`: den Eintrag unter „Apps“ (`…\CurrentVersion\Uninstall\WidgetTea`),
den Installationsort unter dem Herstellerschlüssel `Software\Celestial0579\WidgetTea` und, wenn gewählt, den Autostart
(`…\CurrentVersion\Run`). Die Deinstallation entfernt alle drei, dazu einen Vermerk, den der Task-Manager beim
Abschalten des Autostarts anlegt.
Voraussetzung ist die [.NET Desktop Runtime 10](https://dotnet.microsoft.com/download/dotnet/10.0) (x64, mindestens 10.0.14). Fehlt sie oder ist sie veraltet,
fragt das Setup – auch bei einem Selbst-Update – vor der Installation nach und installiert sie per `winget` (Adminrechte nötig);
wo `winget` fehlt oder scheitert, öffnet es den Download von Microsoft.
Die Abfrage der Benutzerkontensteuerung zeigt Windows dabei oft nicht von selbst, sondern nur als blinkendes Schild in der Taskleiste.
Sicherheitsupdates der Laufzeit kommen danach über Windows Update.

Auf einem ARM64-Windows läuft ForgeGlance in der x64-Emulation und braucht auch dort die x64-Fassung der Laufzeit.
Ist die Umgebungsvariable `DOTNET_ROOT` gesetzt und zeigt sie auf die ARM64-Laufzeit, startet ForgeGlance nicht.
Abhilfe: `DOTNET_ROOT_X64` auf `C:\Program Files\dotnet\x64` setzen.

Das Setup ist vorerst nicht signiert. Edge hält den Download deshalb zunächst zurück („… wird häufig nicht
heruntergeladen“); behalten lässt er sich über das Menü des Eintrags, „Beibehalten“ und „Trotzdem beibehalten“. Startet
man die Datei auf anderem Weg, meldet Windows „Der Computer wurde durch Windows geschützt“; über „Weitere
Informationen“ und „Trotzdem ausführen“ geht es weiter. Ob die Datei vollständig und unverändert
angekommen ist, zeigt der Vergleich mit der Prüfsumme in `…-setup.exe.sha256` aus demselben Release (Groß- und
Kleinschreibung spielt keine Rolle):

```powershell
(Get-FileHash .\ForgeGlance-<version>-setup.exe -Algorithm SHA256).Hash
```

Gegen ein ausgetauschtes Release schützt die Prüfsumme nicht: Wer dort die Setup-Datei ersetzen kann, kann auch die
Prüfsumme anpassen. Das leistete erst eine Signatur. Geprüft wird, ForgeGlance künftig auch über den Microsoft Store
anzubieten. Welche Wege es zu einer Signatur gibt, steht in [docs/signatur.md](docs/signatur.md).

Wer die Nachfrage ablehnt, behält die bisherige Version: Geprüft wird, bevor das Setup irgendetwas anfasst.
Nach einem abgelehnten Selbst-Update schaltet das Setup „Updates automatisch installieren“ aus, weil ForgeGlance
dasselbe Update sonst nach jedem Start erneut lüde. Das Update lässt sich über das Tray-Symbol nachholen,
danach sind automatische Updates wieder an. Bleibt die Nachfrage bei einem Selbst-Update zwei Minuten
unbeantwortet, verfährt das Setup genauso: ForgeGlance läuft in der bisherigen Version weiter, und ein Hinweis
wartet auf dem Bildschirm.

Beim ersten Start öffnet sich das Einstellungsfenster:

![Einstellungen](screenshot-settings.png)

Server-Adresse, Benutzername und Access-Token eintragen (Gitea oder Forgejo → Einstellungen → Anwendungen → Token mit Berechtigung *user: Lesen*),
mit „Verbindung testen“ prüfen und speichern.

Unbeaufsichtigt: `ForgeGlance-<version>-setup.exe /S`. Fehlt dabei die Laufzeit, endet das Setup ohne Nachfrage mit Exitcode 3 und ändert nichts. Bricht es aus einem anderen Grund ab (Exitcode 2), steht die Meldung, die sonst im Fenster käme, in `%TEMP%\ForgeGlance-Setup.log`.

Die Deinstallation entfernt genau die Dateien, die das Setup installiert hat. Liegt im Installationsordner noch etwas anderes,
bleibt es samt Ordner stehen. Einstellungen, Token und Cache bleiben ebenfalls, solange „Benutzerdaten entfernen“ nicht gewählt ist.

## Datenablage

Alles unter `%LOCALAPPDATA%\WidgetTea\`:

| Datei | Inhalt |
|---|---|
| `settings.json` | Adresse, Benutzer, Intervall, Fensterposition – **keine Geheimnisse** |
| `credentials.bin` | Access-Token, DPAPI-verschlüsselt (CurrentUser + App-Entropy), nur für das eigene Windows-Konto lesbar |
| `cache.json` | letzter Stand der Heatmap für den Offline-Betrieb |
| `autoupdate-paused` | leerer Merker, nur nach einem abgelehnten Selbst-Update: Das Setup hat „Updates automatisch installieren“ ausgeschaltet und schaltet es beim nächsten Update wieder ein |

Das Token wird nur über das Einstellungsfenster gesetzt und nie im Klartext auf die Platte geschrieben.

Datenquelle: `GET /api/v1/users/{username}/heatmap` (setzt `ENABLE_USER_HEATMAP = true` voraus, bei Gitea und Forgejo der Standard).

## Updates

ForgeGlance fragt kurz nach dem Start und danach alle 6 Stunden `releases/latest` des Repositorys ab
(`<UpdateRepository>` in `ForgeGlance.csproj`, GitHub, Gitea oder Forgejo). Den künftigen Namen des Repositorys
(`<RenamedRepository>`) fragt es zuerst, damit Updates vor und nach dessen Umbenennung ankommen. Die Fassungen bis 1.1.5
können das nicht: Sie finden Updates nur, solange das Repository `WidgetTea` heißt.
Ist eine neuere Version da, wird das Setup geladen, gegen die mitveröffentlichte `.sha256` geprüft und still mit `/S /RESTART` installiert – oder, wenn
„Updates automatisch installieren“ aus ist, per Tray-Hinweis angeboten. Ohne passende Prüfsumme wird nichts installiert.

Läuft nach einem begonnenen Update noch die alte Version, ist die Installation gescheitert. ForgeGlance versucht dieselbe
Version dann nicht bei jedem Start erneut, sondern frühestens nach 24 Stunden und höchstens dreimal von selbst; über das
Tray-Menü lässt sich das Update jederzeit von Hand starten.

## Bauen & Release

Voraussetzungen: .NET 10 SDK, [NSIS](https://nsis.sourceforge.io/) (`winget install NSIS.NSIS`), für Releases die `gh`-CLI.
Die Skripte laufen unter Windows PowerShell 5.1 und unter PowerShell 7.

Vor einem Push lässt sich unter Linux vorab prüfen, was dort geht: `build/vorpruefung.sh` baut App und Tests mit
Warnungen als Fehler und parst alle PowerShell-Skripte. Tests ausführen und das Setup bauen geht nur unter Windows.

```powershell
.\build\release.ps1            # baut artifacts\<version>\ForgeGlance-<version>-setup.exe (+ .sha256)
.\build\release.ps1 -Publish   # zusätzlich Tag v<version> pushen und GitHub-Release anlegen
```

Für ein neues Release vorher `<Version>` in `ForgeGlance.csproj` erhöhen und nach `main` bringen. `-Publish` veröffentlicht
nur den Stand, der auf `origin` als `main` liegt: Ist ein anderer Commit ausgecheckt (ein Zweig, ein nicht aktualisierter
oder ein noch nicht gepushter Stand), bricht es vor dem Bauen ab.

Das Paket für den Microsoft Store baut `.\build\store-paket.ps1 -Modus anwenden`. Es ist noch nicht eingereicht; was darin
anders ist, steht in [docs/store/paket.md](docs/store/paket.md).

Verlangt eine neue Fassung eine neuere .NET-Laufzeit, `DOTNET_MINPATCH` in `installer/ForgeGlance.nsi` anheben.

### Tests

```powershell
dotnet test --project tests\ForgeGlance.Tests\ForgeGlance.Tests.csproj   # Unit-Tests (Microsoft.Testing.Platform, siehe global.json)
.\tests\release\Test-ReleaseChecks.ps1                     # Sperre von release.ps1 -Publish
```

Bei jedem Pull Request baut die CI (`.github/workflows/ci.yml`) App und Setup, lässt die Unit-Tests laufen und prüft
das Setup still: Neuinstallation, Update vom veröffentlichten 1.0.0, Abbruch ohne passende Laufzeit, das abgelehnte und das
unbeantwortete Selbst-Update, die Deinstallation aus einem Ordner mit fremden Dateien und dass das Setup keine fremden
Programme startet, die neben ihm liegen und wie Hilfsprogramme von Windows heißen, und dass es die laufende App an ihr
selbst erkennt und nicht am Programmnamen, und dass ein Update nur die Dateien der vorigen Fassung entfernt. Das gebaute Setup hängt als Artefakt am Lauf. Die Installer-Prüfungen (`tests\installer\Test-Installer.ps1`)
installieren und deinstallieren ForgeGlance für den angemeldeten Benutzer – sie gehören in die CI, nicht auf den eigenen Rechner.
Die Release-Prüfungen (`tests\release\Test-ReleaseChecks.ps1`) bauen und veröffentlichen nichts: Sie arbeiten mit
Wegwerf-Repositorys in einem eigenen Ordner und laufen überall, wo es git und PowerShell gibt.
Ein zweiter Job stellt das Selbst-Update nach, wie die App es auslöst (`tests\update\Test-SelfUpdate.ps1`): Die gebaute
App fragt einen Update-Server auf dem Runner, lädt ein „neueres" Setup und installiert es; ein zweites Mal scheitert
das Setup, und die App darf es danach nicht bei jedem Start erneut versuchen.
Ein dritter Job läuft auf einem ARM64-Windows (`tests\installer\Test-Arm64.ps1`): Dort muss das Setup die x64-Laufzeit
an ihrem eigenen Ort finden und winget ausdrücklich die x64-Fassung holen.
Veröffentlicht wird in der CI nichts.

## Lizenz

[MIT](LICENSE) © 2026 Tim Heyne
