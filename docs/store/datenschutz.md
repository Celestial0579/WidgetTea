# Datenschutzerklärung für ForgeGlance (Entwurf)

> Entwurf nach dem Programmcode von Version 1.1.5, keine Rechtsberatung. Vor dem Veröffentlichen die Platzhalter in
> spitzen Klammern ausfüllen, die mit [nachlesen] markierten Stellen prüfen und diesen Kasten samt Markierungen entfernen.

## Deutsch

Stand: `<Datum>`

**Verantwortlich:** `<Name und Kontakt>`

**Kurz gesagt:** ForgeGlance schickt dem Entwickler keine Daten. Es gibt keine Werbung, keine Nutzungsstatistik und kein
Benutzerkonto bei uns.

**Was auf deinem Rechner gespeichert wird**

- die Adresse deines Servers (Gitea oder Forgejo), dein Benutzername dort und deine Einstellungen, zum Beispiel die Fensterposition
- dein Access-Token, verschlüsselt mit der Windows-Funktion DPAPI für dein Windows-Konto
- die Zahl deiner Beiträge je Tag, damit das Widget auch ohne Netz etwas anzeigt

**Was übertragen wird**

ForgeGlance fragt regelmäßig den Server (Gitea oder Forgejo) ab, den du einträgst. Dabei gehen dein Benutzername und dein Access-Token an
diesen Server. Wie bei jeder Verbindung sieht er auch deine IP-Adresse. Was er damit macht, bestimmt sein Betreiber.
Trägst du eine Adresse mit `http://` ein, wird das Token unverschlüsselt übertragen. ForgeGlance warnt davor.

Die Fassung aus dem Microsoft Store baut von sich aus keine weiteren Verbindungen auf. Updates liefert der Store, dafür gilt
die Datenschutzerklärung von Microsoft. Die Fassung mit Setup von GitHub fragt zusätzlich bei GitHub nach neuen Versionen
und lädt sie von dort. GitHub sieht dabei deine IP-Adresse und die Version von ForgeGlance. Fehlt die
.NET-Laufzeit, lädt das Setup sie nach Rückfrage von Microsoft.

**Löschen**

Deinstallierst du die Fassung aus dem Store, löscht Windows die von ihr gespeicherten Daten [nachlesen]. Bei der Fassung
mit Setup wählst du bei der Deinstallation „Benutzerdaten entfernen“ oder löschst den Ordner `%LOCALAPPDATA%\WidgetTea`.
Dort liegen auch Daten einer früher installierten Setup-Fassung. Das Access-Token kannst du jederzeit auf deinem Server widerrufen.

## English

Last updated: `<date>`

**Controller:** `<name and contact>`

**In short:** ForgeGlance sends no data to the developer. There are no ads, no usage statistics and no user account with us.

**What is stored on your PC**

- the address of your server (Gitea or Forgejo), your user name there and your settings, such as the window position
- your access token, encrypted for your Windows account with the Windows feature DPAPI
- the number of your contributions per day, so the widget can show something while offline

**What is transmitted**

ForgeGlance regularly queries the server (Gitea or Forgejo) you enter. Your user name and access token are sent to that server. As with any
connection, it also sees your IP address. Its operator decides what happens with this data. If you enter an address starting
with `http://`, the token is transmitted unencrypted. ForgeGlance warns you about this.

The Microsoft Store version makes no other connections on its own. Updates are delivered by the Store, which is covered by
Microsoft's privacy statement. The version with the installer from GitHub also asks GitHub for new versions and downloads
them from there. GitHub then sees your IP address and the version of ForgeGlance. If the .NET runtime is missing, the
installer asks and then downloads it from Microsoft.

**Deletion**

When you uninstall the Store version, Windows deletes the data it stored [nachlesen]. With the installer version, choose
"Benutzerdaten entfernen" (remove user data) when uninstalling, or delete the folder `%LOCALAPPDATA%\WidgetTea`. That folder
also holds data from an installer version you used earlier. You can revoke the access token on your server at any time.
