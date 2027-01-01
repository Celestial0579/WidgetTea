"""Erzeugt die Bilder des Store-Pakets aus Assets/ForgeGlance.ico (nur Python 3, keine Zusatzpakete).

    python3 store/bilder.py pruefen    vergleicht store/Assets mit dem Symbol, ändert nichts
    python3 store/bilder.py anwenden   schreibt fehlende und abweichende Bilder
    python3 store/bilder.py zurueck    nimmt das letzte Anwenden zurück

Der Stand vor dem Anwenden liegt in artifacts/store-bilder-vorher (nicht im Git). Exitcode 0: in Ordnung,
1: Bilder fehlen oder weichen ab, 2: Fehler.

Von Hand geht es auch: das Symbol in einem Bildprogramm öffnen und je Datei aus der Liste, die „pruefen“ bei leerem
Ordner ausgibt, in der genannten Größe als PNG mit durchsichtigem Hintergrund speichern.
"""
import hashlib
import json
import os
import shutil
import struct
import sys
import zlib
from pathlib import Path

WURZEL = Path(__file__).resolve().parent.parent
SYMBOL = WURZEL / "Assets" / "ForgeGlance.ico"
ZIEL = WURZEL / "store" / "Assets"
VORHER = WURZEL / "artifacts" / "store-bilder-vorher"
SIGNATUR = b"\x89PNG\r\n\x1a\n"


class Fehler(Exception):
    pass


# ---- PNG und ICO lesen, PNG schreiben (nur RGBA, 8 Bit) ----

def png_lesen(daten):
    """Gibt (Breite, Höhe, RGBA-Bytes) zurück."""
    if daten[:8] != SIGNATUR:
        raise Fehler("kein PNG")
    pos, idat, kopf = 8, b"", None
    while pos < len(daten):
        laenge, art = struct.unpack(">I4s", daten[pos:pos + 8])
        inhalt = daten[pos + 8:pos + 8 + laenge]
        if art == b"IHDR":
            kopf = struct.unpack(">2I5B", inhalt)
        elif art == b"IDAT":
            idat += inhalt
        pos += 12 + laenge
    if kopf is None or kopf[2:] != (8, 6, 0, 0, 0):
        raise Fehler("nur PNG mit RGBA, 8 Bit, ohne Interlace")
    b, h = kopf[:2]
    roh, zeile, raus = zlib.decompress(idat), b * 4, bytearray()
    davor = bytearray(zeile)
    for y in range(h):
        anfang = y * (zeile + 1)
        filt, akt = roh[anfang], bytearray(roh[anfang + 1:anfang + 1 + zeile])
        for i in range(zeile):
            links = akt[i - 4] if i >= 4 else 0
            oben, schraeg = davor[i], davor[i - 4] if i >= 4 else 0
            if filt == 1:
                plus = links
            elif filt == 2:
                plus = oben
            elif filt == 3:
                plus = (links + oben) // 2
            elif filt == 4:
                p = links + oben - schraeg
                plus = min((links, oben, schraeg), key=lambda w: abs(p - w))   # bei Gleichstand gilt die Reihenfolge
            else:
                plus = 0
            akt[i] = (akt[i] + plus) & 255
        raus += akt
        davor = akt
    return b, h, bytes(raus)


def png_schreiben(bild):
    b, h, punkte = bild

    def block(art, inhalt):
        return struct.pack(">I", len(inhalt)) + art + inhalt + struct.pack(">I", zlib.crc32(art + inhalt))

    roh = b"".join(b"\0" + punkte[y * b * 4:(y + 1) * b * 4] for y in range(h))
    return (SIGNATUR + block(b"IHDR", struct.pack(">2I5B", b, h, 8, 6, 0, 0, 0))
            + block(b"IDAT", zlib.compress(roh, 9)) + block(b"IEND", b""))


def symbol_lesen():
    """Alle Größen aus der ICO-Datei: {Kantenlänge: Bild}."""
    daten = SYMBOL.read_bytes()
    bilder = {}
    for i in range(struct.unpack("<3H", daten[:6])[2]):
        laenge, anfang = struct.unpack("<2I", daten[6 + 16 * i + 8:6 + 16 * i + 16])
        bild = png_lesen(daten[anfang:anfang + laenge])
        bilder[bild[0]] = bild
    return bilder


# ---- Größe ändern ----

def gewichte(alt, neu):
    """Je Zielpunkt die Quellpunkte mit Gewicht (Dreiecksfilter, beim Verkleinern entsprechend breiter)."""
    faktor = alt / neu
    weite = max(1.0, faktor)
    liste = []
    for z in range(neu):
        mitte = (z + 0.5) * faktor
        paare = []
        for q in range(max(0, int(mitte - weite)), min(alt, int(mitte + weite) + 1)):
            g = 1 - abs(q + 0.5 - mitte) / weite
            if g > 0:
                paare.append((q, g))
        summe = sum(g for _, g in paare)
        liste.append([(q, g / summe) for q, g in paare])
    return liste


def skalieren(bild, neu):
    alt, _, punkte = bild
    if neu == alt:
        return bild
    # Mit der Deckkraft malnehmen, sonst bekommen die Ränder einen dunklen Saum.
    quelle = []
    for i in range(0, len(punkte), 4):
        a = punkte[i + 3]
        quelle.append((punkte[i] * a, punkte[i + 1] * a, punkte[i + 2] * a, a))
    gew = gewichte(alt, neu)

    def zeilenweise(feld):
        raus = []
        for y in range(len(feld) // alt):
            zeile = feld[y * alt:(y + 1) * alt]
            for paare in gew:
                raus.append(tuple(sum(zeile[q][k] * g for q, g in paare) for k in range(4)))
        return raus

    def drehen(feld, breite):
        hoehe = len(feld) // breite
        return [feld[y * breite + x] for x in range(breite) for y in range(hoehe)]

    feld = drehen(zeilenweise(drehen(zeilenweise(quelle), neu)), neu)
    raus = bytearray()
    for r, g, b, a in feld:
        deck = round(a)
        raus += bytes((min(255, round(r / a)), min(255, round(g / a)), min(255, round(b / a)), deck)) if deck else b"\0\0\0\0"
    return neu, neu, bytes(raus)


def einpassen(bild, kante):
    """Setzt das Bild mittig auf eine durchsichtige Fläche."""
    klein, _, punkte = bild
    rand = (kante - klein) // 2
    raus = bytearray(kante * kante * 4)
    for y in range(klein):
        anfang = ((y + rand) * kante + rand) * 4
        raus[anfang:anfang + klein * 4] = punkte[y * klein * 4:(y + 1) * klein * 4]
    return kante, kante, bytes(raus)


def alle_bilder():
    """{Dateiname: Bild}. Skaliert wird immer aus der größten Fassung im Symbol."""
    symbol = symbol_lesen()
    gross = symbol[max(symbol)]
    raus = {}
    # Kantenlänge bei 100 %, Anteil des Symbols daran: Die Kachel bekommt einen Rand, die kleinen Bilder nicht.
    for name, kante, anteil in (("Square44x44Logo", 44, 1), ("Square150x150Logo", 150, 2 / 3), ("StoreLogo", 50, 1)):
        for prozent in (100, 125, 150, 200, 400):
            # Halbe Punkte werden aufgerundet (62,5 → 63).
            ganz = (kante * prozent + 50) // 100
            innen = round(ganz * anteil)
            innen -= (ganz - innen) % 2
            raus[f"{name}.scale-{prozent}.png"] = einpassen(skalieren(gross, innen), ganz)
    # Taskleiste und Startmenü: diese Größen stehen schon im Symbol und werden unverändert übernommen.
    for kante in (16, 24, 32, 48, 256):
        for form in ("", "_altform-unplated", "_altform-lightunplated"):
            raus[f"Square44x44Logo.targetsize-{kante}{form}.png"] = symbol[kante]
    return raus


# ---- Modi ----

def abweichungen(soll):
    """Verglichen werden die Bildpunkte: Die Packung im PNG darf je nach Python-Fassung anders ausfallen."""
    liste = []
    for name, bild in soll.items():
        datei = ZIEL / name
        if not datei.exists():
            liste.append((name, "fehlt"))
            continue
        try:
            gleich = png_lesen(datei.read_bytes()) == bild
        except (Fehler, struct.error, zlib.error, IndexError):
            gleich = False
        if not gleich:
            liste.append((name, "weicht ab"))
    return liste


def summe(datei):
    return hashlib.sha256(datei.read_bytes()).hexdigest()


def schreiben(datei, daten):
    neben = datei.with_name(datei.name + ".tmp")
    neben.write_bytes(daten)
    os.replace(neben, datei)


def pruefen():
    soll = alle_bilder()
    offen = abweichungen(soll)
    for name, grund in offen:
        print(f"{grund}: {name} ({soll[name][0]} x {soll[name][1]})")
    print(f"{len(soll) - len(offen)} von {len(soll)} Bildern in Ordnung")
    return 1 if offen else 0


def anwenden():
    soll = alle_bilder()
    offen = abweichungen(soll)
    if not offen:
        print("Nichts zu tun, alle Bilder sind aktuell.")
        return 0
    if VORHER.exists():
        shutil.rmtree(VORHER)
    VORHER.mkdir(parents=True)
    ZIEL.mkdir(parents=True, exist_ok=True)
    neu = {name: png_schreiben(soll[name]) for name, _ in offen}
    for name in neu:
        if (ZIEL / name).exists():
            shutil.copyfile(ZIEL / name, VORHER / name)
    # Der Vermerk steht vor dem ersten Schreiben: So lässt sich auch ein abgebrochenes Anwenden zurücknehmen.
    schreiben(VORHER / "stand.json", json.dumps({n: hashlib.sha256(d).hexdigest() for n, d in neu.items()}, indent=1).encode())
    for name, daten in neu.items():
        schreiben(ZIEL / name, daten)
    rest = abweichungen(soll)
    if rest:
        raise Fehler(f"nach dem Schreiben weichen noch {len(rest)} Bilder ab")
    print(f"{len(neu)} Bilder geschrieben nach {ZIEL}")
    return 0


def zurueck():
    if not (VORHER / "stand.json").exists():
        raise Fehler("kein früherer Stand vorhanden, nichts zurückgenommen")
    stand = json.loads((VORHER / "stand.json").read_text())
    # Erst alles prüfen, dann erst ändern: Was seit dem Anwenden von Hand geändert wurde, geht sonst verloren.
    for name, erwartet in stand.items():
        datei, alt = ZIEL / name, VORHER / name
        if datei.exists() and summe(datei) != erwartet and not (alt.exists() and summe(datei) == summe(alt)):
            raise Fehler(f"{name} wurde seit dem Anwenden geändert, nichts zurückgenommen")
    for name in stand:
        if (VORHER / name).exists():
            schreiben(ZIEL / name, (VORHER / name).read_bytes())
        else:
            (ZIEL / name).unlink(missing_ok=True)
    shutil.rmtree(VORHER)
    print(f"{len(stand)} Bilder auf den früheren Stand gebracht")
    return 0


if __name__ == "__main__":
    modi = {"pruefen": pruefen, "anwenden": anwenden, "zurueck": zurueck}
    if len(sys.argv) != 2 or sys.argv[1] not in modi:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    try:
        sys.exit(modi[sys.argv[1]]())
    except (Fehler, OSError, ValueError, KeyError) as fehler:
        print(f"FEHLER: {fehler}", file=sys.stderr)
        sys.exit(2)
