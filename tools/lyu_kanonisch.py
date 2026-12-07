#!/usr/bin/env python3
"""tools/lyu_kanonisch.py — eine .lyu ohne ihren Erzeugervermerk ausgeben.

#2783 hat den erzeugenden Compilerstand in die .lyu geschrieben
(Deklarationsart 14). Das war und ist richtig: ohne ihn liess sich einem
Artefakt nicht ansehen, von welchem Compiler es stammt, und die Untersuchung
von #2753 hat das acht Messungen gekostet.

Es hatte aber eine Folge, die erst beim naechsten Versionsbump auffiel: der
Vermerk ist Teil der Bytes. Damit wurden ALLE 514 eingecheckten Vorkompilate
bei jedem Bump "veraltet" -- `tools/make_deb.sh` wies den Paketbau ab und
`tests/paket_lyu_frisch_2557_test.sh` meldete sie als stale, obwohl sich an
den QUELLEN nichts geaendert hatte. Jeder PR haette 514 geaenderte
Binaerdateien getragen.

Die Frage, die beide Stellen stellen, lautet: "gehoert dieses Vorkompilat zu
dieser Quelle?" -- und ihre Antwort darf nicht davon abhaengen, WER es gebaut
hat. Dieses Werkzeug stellt deshalb eine kanonische Form her: dieselbe Datei
ohne den Vermerk. Zwei Dateien, die sich nur im Erzeuger unterscheiden, sind
kanonisch gleich.

Das Ergebnis ist KEINE gueltige .lyu (die Eintragszahl im Abschnitt stimmt
danach nicht mehr) und ausdruecklich nur zum VERGLEICHEN gedacht. Beide Seiten
werden gleich behandelt, also ist der Vergleich tragfaehig.

Aufruf:  lyu_kanonisch.py <ein.lyu> <aus.bin>
"""
import re
import struct
import sys


def ohne_erzeuger(d: bytes) -> bytes:
    """Entfernt den Eintrag der Art 14 (Erzeugerstand), falls vorhanden.

    Der Eintrag hat die Gestalt

        0x0E | u32 Restlaenge | u16 Namenslaenge (0) | u16 Textlaenge | Text

    Gesucht wird nach genau dieser Gestalt und nicht nach dem Versionsmuster
    allein: eine Zeichenkette wie "1.2.60B" kann auch als Nutzdatum in einer
    Unit stehen (etwa in einer Fehlermeldung), und die darf dieses Werkzeug
    nicht anfassen.
    """
    i = 0
    n = len(d)
    while True:
        i = d.find(b"\x0e", i)
        if i < 0 or i + 9 > n:
            return d
        laenge = struct.unpack_from("<I", d, i + 1)[0]
        ende = i + 5 + laenge
        if laenge < 6 or ende > n:
            i += 1
            continue
        namensLaenge = struct.unpack_from("<H", d, i + 5)[0]
        textLaenge = struct.unpack_from("<H", d, i + 7)[0]
        if namensLaenge != 0 or textLaenge != laenge - 4:
            i += 1
            continue
        text = d[i + 9:i + 9 + textLaenge]
        # Ein Versionsstand, nichts anderes: MAJOR.MINOR.TAG + Suffix.
        if not re.fullmatch(rb"[0-9]+\.[0-9]+\.[0-9]+[A-Z]+", text):
            i += 1
            continue
        return d[:i] + d[ende:]


def main() -> int:
    if len(sys.argv) != 3:
        sys.stderr.write("Aufruf: lyu_kanonisch.py <ein.lyu> <aus.bin>\n")
        return 2
    with open(sys.argv[1], "rb") as f:
        d = f.read()
    with open(sys.argv[2], "wb") as f:
        f.write(ohne_erzeuger(d))
    return 0


if __name__ == "__main__":
    sys.exit(main())
