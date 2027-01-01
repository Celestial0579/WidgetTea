# Das Paket für den Microsoft Store

Das Paket ist vorbereitet, aber noch nicht eingereicht. Das Setup und sein Selbst-Update bleiben, wie sie sind.
Was der Besitzer tun muss, steht in der [Schrittliste](anleitung.md), die Texte für die Store-Seite in
[texte.md](texte.md), der Entwurf zum Datenschutz in [datenschutz.md](datenschutz.md).

**[nachlesen]** heißt: Diese Angabe zu Windows oder zu Microsofts Regeln stammt aus dem Gedächtnis. Vor dem Einreichen bei
Microsoft nachlesen.

## Gewählter Weg

Eine Paketbeschreibung (`store/AppxManifest.xml`) und ein Skript (`build/store-paket.ps1`), das `dotnet publish` und die
Werkzeuge aus dem Windows SDK aufruft. Ein WAP-Projekt wäre ein zweites Projekt samt Projektmappe und braucht die
Bauwerkzeuge von Visual Studio [nachlesen]. ForgeGlance hat nur eine Projektdatei und baut schon das Setup per Skript.

## Was im Paket anders ist

| Punkt | Setup | Store-Paket |
|---|---|---|
| Updates | ForgeGlance fragt GitHub und installiert selbst | Eigene Update-Funktion ist aus, Menüpunkt und Häkchen fehlen. Updates bringt der Store. |
| Autostart | Eintrag in der Registry, im Setup abwählbar | Eintrag im Paket, anfangs aus. Einschalten in ForgeGlance oder in Windows unter „Autostart-Apps“. |
| Autostart in Windows abgeschaltet | ForgeGlance kann ihn wieder einschalten | Das kann nur der Nutzer selbst [nachlesen]. ForgeGlance öffnet dafür die Windows-Seite „Autostart-Apps“. |
| .NET-Laufzeit | wird bei Bedarf nachinstalliert | steckt im Paket, weil der Store sie nicht nachinstallieren kann [nachlesen]. Das Paket wird dadurch deutlich größer. |
| Registry | Einträge für „Apps“, Installationsort, Autostart | keine eigenen Einträge |
| Einstellungen, Token, Cache | `%LOCALAPPDATA%\WidgetTea` | Das Programm nutzt denselben Pfad. Windows leitet neue Dateien in den Ordner des Pakets um: `%LOCALAPPDATA%\Packages\<Paket>\LocalCache\Local\WidgetTea` [nachlesen]. |
| Deinstallation | Daten bleiben, wenn man nichts anderes wählt | Windows löscht die Daten im Ordner des Pakets mit [nachlesen] |
| Windows | 10 und 11 | ab Windows 10 Version 2004 |

**Laufzeit im Paket:** Sicherheitsupdates für .NET kommen dann nicht mehr über Windows Update. Dafür braucht es jeweils ein
neues Paket im Store.

**Fähigkeiten:** nur `runFullTrust`, die jedes gewöhnliche Desktop-Programm im Paket braucht [nachlesen]. Eine Netzwerk-Fähigkeit
brauchen nur Apps in der Sandbox [nachlesen].

### Wechsel vom Setup zum Store

Das mit dem Setup installierte ForgeGlance (bis 1.1.5 WidgetTea) zuerst deinstallieren, **ohne** „Benutzerdaten entfernen“ zu wählen. Beide zugleich laufen nicht: Das
zweite beendet sich beim Start ohne Meldung. Die alten Einstellungen und das Token sollte das Store-Paket weiter lesen
können [nachlesen und ausprobieren]. Diese alten Dateien bleiben auch nach dem Entfernen des Store-Pakets liegen.

### Änderungen im Code

Alles hängt am Schalter `StorePackage=true`, den nur `build/store-paket.ps1` setzt.

- `ForgeGlance.csproj`: Mit dem Schalter kommt die Update-Quelle nicht ins Programm. Damit ist das Selbst-Update aus.
- `Autostart.cs`: eigener Teil für den Autostart des Pakets. Er läuft nur in einem installierten Paket. Die EXE aus dem
  Store-Bau direkt zu starten, schlägt deshalb fehl.
- `SettingsWindow.xaml.cs`, `TrayIcon.cs`: Ohne Update-Quelle sind Häkchen und Menüpunkt weg. Bisher waren sie dann grau.
  Im veröffentlichten Setup ist eine Quelle hinterlegt, dort ändert sich nichts.

## Bauen

Gebraucht werden Windows, das .NET 10 SDK und das Windows SDK.

```powershell
.\build\store-paket.ps1                                  # nur prüfen
.\build\store-paket.ps1 -Modus anwenden                  # unsigniertes Paket zum Einreichen
.\build\store-paket.ps1 -Modus anwenden -Testsignatur    # zusätzlich ein selbst signiertes zum Testen
.\build\store-paket.ps1 -Modus zurueck                   # artifacts\store löschen
```

Alles landet in `artifacts\store`. GitHub baut bei jedem Lauf das unsignierte Paket und legt es 14 Tage als
`ForgeGlance-Store-Paket` ab. Die Paketversion ist `<Version>` aus `ForgeGlance.csproj` mit angehängter `.0`.

### Von Hand

1. `dotnet publish ForgeGlance.csproj -c Release -r win-x64 --self-contained true -p:StorePackage=true -p:DebugType=none -o paket`
2. `store\AppxManifest.xml` und den Ordner `store\Assets` nach `paket` kopieren. In der Kopie des Manifests die Version
   eintragen, etwa `1.2.3.0`.
3. Den Ordner `store\Assets` zusätzlich nach `bilder\Assets` kopieren, dann:
   `makepri createconfig /cf priconfig.xml /dq de-DE`. In `priconfig.xml` den Abschnitt `<packaging>` löschen, danach
   `makepri new /pr bilder /cf priconfig.xml /in <Identity Name> /of paket\resources.pri`
4. `makeappx pack /d paket /p ForgeGlance.msix`

### Bilder

`python3 store/bilder.py pruefen`, `anwenden` oder `zurueck`. Das Skript rechnet alle Größen aus `Assets/ForgeGlance.ico`
und braucht nur Python 3. Der Weg von Hand steht am Anfang des Skripts.

## Auf dem eigenen Rechner testen

**Ohne Zertifikat (einfacher):** In Windows den Entwicklermodus einschalten, das Paket bauen, dann:

```powershell
Add-AppxPackage -Register .\artifacts\store\paket\AppxManifest.xml
```

Solange ForgeGlance so angemeldet ist, muss der Ordner `artifacts\store\paket` bleiben.

**Mit dem selbst signierten Paket:** Windows installiert es erst, wenn das Testzertifikat als vertrauenswürdig eingetragen
ist. Das Bauskript tut das nicht. Wer es will, trägt es in einer PowerShell als Administrator selbst ein und nimmt es nach
dem Test wieder heraus:

```powershell
$z = Import-Certificate -FilePath .\artifacts\store\ForgeGlance-test.cer -CertStoreLocation Cert:\LocalMachine\TrustedPeople
Add-AppxPackage (Get-ChildItem .\artifacts\store\ForgeGlance-*-test.msix).FullName
# nach dem Test, im selben Fenster:
Remove-Item "Cert:\LocalMachine\TrustedPeople\$($z.Thumbprint)"
```

Entfernen, bei beiden Wegen: `Get-AppxPackage *ForgeGlance* | Remove-AppxPackage`

### Was zu prüfen ist

1. ForgeGlance startet aus dem Startmenü, das Widget liegt unter den Fenstern und bleibt bei Win+D sichtbar.
2. Symbole in Startmenü, Suche und „Installierte Apps“ sind scharf.
3. Verbindung testen, speichern, beenden, neu starten: Einstellungen und Token sind noch da.
4. Im Tray-Menü fehlt „Nach Updates suchen“, in den Einstellungen „Updates automatisch installieren“.
5. Autostart einschalten, abmelden, anmelden: ForgeGlance läuft. Dann im Task-Manager abschalten und in ForgeGlance wieder
   einschalten: Die Windows-Seite „Autostart-Apps“ öffnet sich.
6. Wechsel vom Setup: Die alten Einstellungen werden übernommen.
7. Das „Windows App Certification Kit“ aus dem Windows SDK über das Paket laufen lassen.
