# Texte für die Store-Seite

**[nachlesen]** heißt: aus dem Gedächtnis, vor dem Einreichen bei Microsoft nachlesen. Das gilt auch für alle
Feldnamen und die Fragen zur Alterseinstufung: Das Formular kann heute anders aussehen.

## Deutsch

**Name:** WidgetTea

**Kurzbeschreibung:** Zeigt deine Gitea-Beiträge als Heatmap auf dem Windows-Desktop.

**Beschreibung:**

WidgetTea zeigt deine Beiträge aus Gitea als Heatmap direkt auf dem Desktop. Das Widget liegt unter allen Fenstern und bleibt
auch bei Win+D sichtbar. In der Taskleiste und bei Alt+Tab taucht es nicht auf.

Du brauchst einen Gitea-Server, ein Konto dort und ein Access-Token mit der Berechtigung „user: Lesen“.

WidgetTea gleicht alle paar Minuten ab, außerdem nach einem Netzwechsel und nach dem Standby. Ist der Server nicht
erreichbar, siehst du den letzten Stand. Das Token wird verschlüsselt in deinem Windows-Profil gespeichert.

WidgetTea ist freie Software unter der MIT-Lizenz und kein offizielles Programm des Gitea-Projekts. Die Oberfläche ist
Deutsch.

**Funktionen:**

- Heatmap der letzten 53 Wochen mit Jahressumme und aktueller Serie
- Anzahl der Beiträge je Tag beim Überfahren mit der Maus
- Zeigt offline den letzten Stand
- Frei verschiebbar, Position lässt sich fixieren
- Start mit Windows möglich
- Ohne Werbung und ohne Nutzungsstatistik

**Suchbegriffe:** Gitea, Heatmap, Widget, Desktop, Git, Beiträge

## English

**Name:** WidgetTea

**Short description:** Shows your Gitea contributions as a heatmap on the Windows desktop.

**Description:**

WidgetTea shows your Gitea contributions as a heatmap right on your desktop. The widget sits below all windows and stays
visible when you press Win+D. It does not appear in the taskbar or in Alt+Tab.

You need a Gitea server, an account on it and an access token with read permission for "user".

WidgetTea refreshes every few minutes, and also after network changes and after standby. If the server cannot be reached, you
see the last known state. The token is stored encrypted in your Windows profile.

WidgetTea is free software under the MIT license and not an official program of the Gitea project. The user interface is in
German only.

**Features:**

- Heatmap of the last 53 weeks with yearly total and current streak
- Number of contributions per day on mouse-over
- Shows the last known state while offline
- Can be moved freely and locked in place
- Can start with Windows
- No ads and no usage statistics

**Search terms:** Gitea, heatmap, widget, desktop, Git, contributions

## Weitere Angaben

| Feld | Vorschlag |
|---|---|
| Kategorie | Entwicklertools |
| Preis | kostenlos |
| Webseite | https://github.com/Celestial0579/WidgetTea |
| Support | https://github.com/Celestial0579/WidgetTea/issues |
| Datenschutz | öffentliche Adresse der fertigen [Datenschutzerklärung](datenschutz.md) |
| Logo für die Store-Seite | `store/Assets/Square150x150Logo.scale-200.png` (300 × 300) [nachlesen] |
| Bildschirmfotos | mindestens eines, 1366 × 768 oder größer [nachlesen]. Die Bilder im Repository sind dafür zu klein. |

**Begründung für `runFullTrust`** (danach fragt Microsoft beim Einreichen [nachlesen]):

> WidgetTea is an existing WPF desktop application (.NET) packaged as MSIX. It needs runFullTrust because it runs as a regular
> desktop process: it places its window at desktop level using Win32 window functions and shows a notification area icon. It
> does not require administrator rights.

**Hinweise für die Prüfer:** WidgetTea zeigt ohne Gitea-Server nur ein leeres Raster. Die Prüfer brauchen deshalb
vermutlich einen Zugang zum Ausprobieren [nachlesen]. Dafür ein eigenes Testkonto mit einem Token anlegen, das nur
„user: Lesen“ darf, und es nach der Prüfung widerrufen. Die Zugangsdaten nur im Partner Center eintragen, nie im Repository.

> WidgetTea needs a Gitea server. On first start the settings window opens. Enter server address ("Gitea-Adresse"), user name
> ("Benutzername") and access token ("Access-Token") as given below, click "Verbindung testen" (test connection), then
> "Speichern" (save). The heatmap appears on the desktop, below all other windows. To quit, right-click the tray icon and
> choose "Beenden".

## Alterseinstufung

Der Fragebogen kommt von der IARC, die Einstufung ergibt sich aus den Antworten [nachlesen]. Die Antworten hier folgen aus
dem Code.

| Frage | Antwort | Warum |
|---|---|---|
| Art der App | Hilfsprogramm, kein Spiel | zeigt eine Statistik an |
| Gewalt, Angst, Sexualität, Schimpfwörter, Drogen, Glücksspiel | Nein | kommt nicht vor |
| Können Nutzer miteinander reden oder Inhalte austauschen? | Nein | WidgetTea liest nur Zahlen vom eingetragenen Server |
| Teilt die App den Standort mit anderen? | Nein | wird nicht abgefragt |
| Gibt die App persönliche Daten an Dritte weiter? | Fragetext genau lesen | Benutzername und Token gehen nur an den Server, den der Nutzer selbst einträgt. Der Entwickler bekommt nichts. |
| Käufe in der App oder Werbung? | Nein | gibt es nicht |
| Freier Zugang zum Internet, eingebauter Browser? | Nein | Ein Link öffnet die Token-Seite des eigenen Gitea im normalen Browser. |
