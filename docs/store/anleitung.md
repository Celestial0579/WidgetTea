# ForgeGlance in den Microsoft Store bringen: Schrittliste

Für den Besitzer. **[nachlesen]** heißt: aus dem Gedächtnis, vor dem Einreichen bei Microsoft nachlesen. Die Namen der
Seiten und Knöpfe im Partner Center können heute anders lauten.

## Zuerst entscheiden

1. **Privat oder als Firma?** Für eine Privatperson passt das Konto „Einzelperson“. Die Art lässt sich später schwer
   ändern [nachlesen].
2. **Welcher Herausgebername?** Er steht öffentlich im Store. Er muss frei sein und darf keine fremde Marke verletzen
   [nachlesen].
3. **Händler oder nicht?** In der EU fragt Microsoft danach. Wer als Händler gilt, dessen Kontaktdaten stehen öffentlich
   im Store [nachlesen]. Im Zweifel beraten lassen.
4. **Laufzeit im Paket in Ordnung?** Dann braucht es für Sicherheitsupdates von .NET jeweils ein neues Paket im Store.
5. **In welchen Ländern?** Die Oberfläche gibt es nur auf Deutsch.
6. **Bleibt das Setup auf GitHub?** Vorgesehen ist: ja, beide nebeneinander.

## Schritte

- [ ] **1. Entwicklerkonto anlegen.** Im [Partner Center](https://partner.microsoft.com/dashboard) mit einem Microsoft-Konto
      anmelden und für das Windows-Programm registrieren. Zweite Anmeldestufe einschalten. Microsoft prüft die Identität
      mit Ausweis und Selfie. Für Einzelpersonen ist das kostenlos. Das Land lässt sich später nicht ändern
      ([Anleitung von Microsoft](https://learn.microsoft.com/windows/apps/publish/whats-new-individual-developer), gelesen am 31.12.2026).
- [ ] **2. Namen reservieren.** Neue App vom Typ MSIX anlegen und „ForgeGlance“ reservieren. Ist der Name vergeben, braucht es
      einen anderen. Die Reservierung verfällt, wenn man lange nichts einreicht [nachlesen].
- [ ] **3. Drei Angaben übernehmen.** Auf der Seite „Produktidentität“ stehen Name, Publisher und PublisherDisplayName. Sie
      ersetzen Zeichen für Zeichen die Platzhalter in `store/AppxManifest.xml`. Heißt die App anders als „ForgeGlance“, dort
      auch `DisplayName` unter `Properties` anpassen.
- [ ] **4. Paket bauen.** `.\build\store-paket.ps1 -Modus anwenden`, oder das Artefakt `ForgeGlance-Store-Paket` aus dem
      GitHub-Lauf nehmen. Die Warnung zu den Platzhaltern darf nicht mehr erscheinen.
- [ ] **5. Testen.** Die Liste „Was zu prüfen ist“ in [paket.md](paket.md) auf einem echten Windows durchgehen.
- [ ] **6. Datenschutzerklärung veröffentlichen.** Den [Entwurf](datenschutz.md) prüfen, ausfüllen und unter einer
      öffentlichen Adresse ablegen, zum Beispiel im GitHub-Repository.
- [ ] **7. Bildschirmfotos machen.** Vom Store-Paket, ohne fremde Namen oder interne Adressen im Bild.
- [ ] **8. Einreichung ausfüllen.** Preis, Länder, Kategorie, Texte, Alterseinstufung und die Begründung für `runFullTrust`
      stehen in [texte.md](texte.md). Dort steht auch, was die Prüfer brauchen.
- [ ] **9. Paket hochladen.** Die Datei `ForgeGlance-<version>-store.msix`, **nicht** die mit `-test`. Sie ist absichtlich
      unsigniert, der Store signiert sie selbst
      ([Quelle](https://learn.microsoft.com/windows/apps/package-and-deploy/code-signing-options), gelesen am 31.12.2026).
- [ ] **10. Veröffentlichung auf „von Hand“ stellen,** falls du nach der Prüfung selbst bestimmen willst, wann es losgeht
      [nachlesen]. Dann einreichen.
- [ ] **11. Nach der Freigabe** aus dem Store installieren und kurz testen. Danach README und
      [signatur.md](../signatur.md) anpassen: Dort steht noch, dass der Store geprüft wird.

## Spätere Updates

Der Store bekommt neue Fassungen nicht von allein. Nach jedem Release auf GitHub das neue Paket hochladen. Jede neue Fassung
braucht eine höhere Version, und die letzte der vier Stellen muss 0 sein [nachlesen]. Das Bauskript hängt die `.0` an.

## Falls Microsoft ablehnt

Der Grund steht im Bericht zur Prüfung. Beheben, `<Version>` erhöhen, falls das Paket neu gebaut werden muss, und wieder
einreichen.
