#!/usr/bin/env bash
# tools/lyu_baum_pruefen.sh <arch> — ist der Vorkompilatbaum einer Architektur
# vollstaendig, und ist jede Luecke erklaert? (#2536)
#
# Warum es das gibt: `precompile-units` ist in Pass 2 streng und bricht beim
# ersten Fehlschlag ab. Fuer x86_64 ist das richtig -- dort gibt es keine
# zielbedingten Luecken. Fuer ein IR-Ziel wie lyxos gibt es sie: neun Units
# uebersetzen dort NICHT und sollen es auch nicht (Bluetooth-Sockets, rohe
# Linux-Wrapper, security_ext_x86). Ohne Liste waere das Ziel dauerhaft rot und
# niemand unterschiede gewollt von kaputt -- dieselbe Aufgabe, die
# tests/known-red.txt fuer Tests hat.
#
# BEIDE Richtungen, denn eine Liste, die nur entschuldigt, verfault:
#   * Unit fehlt und steht NICHT in der Liste      -> FEHLER (echte Luecke)
#   * Unit fehlt und steht     in der Liste        -> ausgenommen, mit Grund
#   * Unit uebersetzt, steht aber in der Liste     -> FEHLER (Eintrag ist
#     ueberholt; er wuerde den naechsten echten Fall verdecken)
set -u
ARCH="${1:?Aufruf: lyu_baum_pruefen.sh <arch>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Der Baum ist ueber LYU_BAUM austauschbar. Grund: tests/paket_lyu_inhalt_2696
# stellt den Fall "stale Vorkompilat" her, indem es eine Datei VERAENDERT --
# und tat das bis #2960 an der echten, eingecheckten Datei. Im parallelen Lauf
# sah jeder andere Test, der gegen den Baum uebersetzt, waehrenddessen einen
# kaputten Baum: `make test` meldete lyu_baum_benutzung rot ("Modul nicht
# gefunden 'std.io'"), waehrend derselbe Test EINZELN gruen war -- der
# Befund hing an der Reihenfolge im parallelen Lauf. Mit Override
# arbeitet der Hersteller des Falls auf einer Kopie.
BAUM="${LYU_BAUM:-$ROOT/lyx-compiler/usr/include/lyx/units/$ARCH}"
# Auch die Ausnahmeliste ist austauschbar (LYU_AUSNAHMEN), aus demselben Grund
# wie LYU_BAUM: tests/lyu_arch_lyxos_2536 haengt zum Messen einen falschen
# Eintrag an die echte Liste im Repo. Parallel dazu sah jeder andere
# Baum-Test diesen Eintrag.
AUSN="${LYU_AUSNAHMEN:-$ROOT/tools/dist_units_ausnahmen_$ARCH.txt}"
[ -f "$AUSN" ] || AUSN=/dev/null

fehlt=0; ausgenommen=0; ueberholt=0; da=0
while IFS= read -r q; do
  rel="${q#*/}"; pfx="${q%%/*}"
  lyu="$BAUM/$pfx/${rel%.lyx}.lyu"
  grund="$(sed -n "s|^$q[[:space:]]*#[[:space:]]*||p" "$AUSN" 2>/dev/null | head -1)"
  if [ -s "$lyu" ]; then
    da=$((da+1))
    if [ -n "$grund" ]; then
      echo "UEBERHOLT  $q — uebersetzt wieder, Eintrag in $(basename "$AUSN") streichen"
      ueberholt=$((ueberholt+1))
    fi
  elif [ -n "$grund" ]; then
    ausgenommen=$((ausgenommen+1))
  else
    echo "FEHLT      $q"
    fehlt=$((fehlt+1))
  fi
done < <( cd "$ROOT" && find std data -name '*.lyx' 2>/dev/null | sort )

echo "$ARCH: $da .lyu, $ausgenommen ausgenommen, $fehlt ohne Erklaerung, $ueberholt ueberholt"

# ── #2696: der INHALT, nicht nur die Anzahl ────────────────────────────────
#
# Bis hierher zaehlte diese Pruefung Dateien. Genau daran ist ein Paket
# vorbeigekommen: `lyxc 1.2.53A` lieferte `std/process_ext.lyu` und
# `std/signals.lyu` OHNE die Funktionen aus, die die Quellen seit PR #2694
# haben — gemessen am installierten Paket:
#
#     $ lyxc --std-path=/usr/include/lyx/units/x86_64 probe.lyx -o probe
#     sema error (line 7): undefined function 'Umask'
#
# Die Meldung des Paketbaus war dabei gruen ("513 .lyu, 0 ohne Erklaerung"),
# denn die Dateien WAREN da. Sie waren nur alt: neuer als Quelle und `lyxc`
# (Zeitstempel 07:32 gegen 20:36 des Vortags), also hielt `make` sie fuer
# aktuell und packte sie ein. Fuer den Nutzer ist das unsichtbar — Compiler
# und Paketversion stimmen, nur der Inhalt nicht. Dieselbe Klasse wie
# #2626/#2647/#2649, nur auf der Auslieferungsseite.
#
# Geprueft wird deshalb, dass JEDER exportierte Name der Quelle im Vorkompilat
# vorkommt. Das ist grob und absichtlich nicht am Dateiformat gebaut: die
# Namen stehen als Text im `.lyu`, und das genuegt fuer die Frage "stammt
# diese Datei von dieser Quelle".
#
# BEIDE SEITEN, denn eine Erhebung, die nichts findet, bestuende sonst
# stillschweigend:
#   * Quelle exportiert Namen, im .lyu fehlt einer   -> FEHLER (stale)
#   * Quelle exportiert nichts                       -> gezaehlt und genannt
#   * die Erhebung findet NIRGENDS einen Namen       -> FEHLER (Werkzeug tot)
#
# Gemessen am Stand 1.2.53A (x86_64): 487 Units mit allen Namen, 12 nur mit
# `pub con`/`pub type` (alle vorhanden), 3 ohne jeden Export (pdf, svg,
# system). Die stale Fassung von process_ext waere "ein Name fehlt" gewesen.
python3 -I - "$ROOT" "$BAUM" <<'PYEOF' || exit 1
import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
baum = pathlib.Path(sys.argv[2])
muster = re.compile(r'^\s*pub (?:fn|con|type)\s+([A-Za-z_][A-Za-z0-9_]*)', re.M)
stale = []; ohne_export = []; mit_namen = 0; gefunden_gesamt = 0
for q in sorted(list((root / 'std').rglob('*.lyx')) + list((root / 'data').rglob('*.lyx'))):
    rel = q.relative_to(root)
    lyu = baum / rel.with_suffix('.lyu')
    if not lyu.exists():
        continue                      # Luecken beurteilt der Teil oben
    namen = muster.findall(q.read_text(errors='replace'))
    if not namen:
        ohne_export.append(str(rel)); continue
    mit_namen += 1
    blob = lyu.read_bytes()
    fehlend = [n for n in namen if n.encode() not in blob]
    gefunden_gesamt += len(namen) - len(fehlend)
    if fehlend:
        stale.append((str(rel), fehlend[:4], len(fehlend), len(namen)))

if mit_namen and gefunden_gesamt == 0:
    print("FEHLER: die Namenserhebung findet in KEINEM Vorkompilat einen Namen —")
    print("        das Werkzeug misst nichts. Format geaendert? Erst das klaeren.")
    sys.exit(1)

print(f"  Inhalt: {mit_namen - len(stale)} Units tragen jeden exportierten Namen, "
      f"{len(ohne_export)} ohne Export")
if stale:
    print(f"FEHLER: {len(stale)} Vorkompilat(e) passen NICHT zu ihrer Quelle:")
    for rel, bsp, nf, ng in stale:
        print(f"    {rel}: {nf} von {ng} Namen fehlen, u. a. {', '.join(bsp)}")
    print("    Die Datei ist alt. `make` sieht sie als aktuell an, wenn ihr")
    print("    Zeitstempel neuer ist als Quelle und lyxc — loeschen und neu")
    print("    erzeugen, nicht auf den Zeitstempel verlassen (#2696).")
    sys.exit(1)
PYEOF

# ── #2765/#2766: den Baum BENUTZEN, nicht nur zaehlen.
#
# Bis hierher zaehlt dieses Skript Dateien und prueft, dass jede Unit ihre
# exportierten NAMEN traegt. Beides war fuer zwei kaputte Baeume gruen:
#
#   * #2765: der win64-Baum meldete "513 .lyu, 0 ohne Erklaerung" und war
#     nicht konsumierbar -- schon `import std.io;` scheiterte am
#     StringBuilder-Layout (Datei 24/0 gegen Ziel 32/1).
#   * #2766: der x86_64-Baum meldete "511 Units tragen jeden exportierten
#     Namen", und gegen ihn liess sich keine LyxVision-Anwendung bauen: die
#     Methoden von TApplication hatten im Erzeugnis keinen Rumpf. Der NAME war
#     da, der Code dahinter nicht.
#
# Die Aussage "der Baum ist in Ordnung" kann nur eine Uebersetzung GEGEN den
# Baum tragen. Zwei Stufen, weil die beiden Faelle verschieden auffallen:
#
#   Stufe 1 (jeder Baum): uebersetzen. Faengt #2765.
#   Stufe 2 (nur x86_64): AUSFUEHREN. #2766 uebersetzte fehlerfrei und brach
#           erst zur Laufzeit ab -- eine Uebersetzung allein haette ihn nicht
#           gefunden. Ausfuehren geht nur auf dem eigenen Ziel.
#
# Das Ziel kommt als $2 vom Makefile (`--target=...`), das die Zuordnung
# Baum->Ziel schon hat; ohne $2 wird diese Pruefung uebersprungen, damit ein
# Aufruf von Hand weiter funktioniert.
ZIEL="${2-}"
BENUTZT_OK=1
if [ -z "$ZIEL" ] && [ "$ARCH" != "x86_64" ]; then
  echo "$ARCH: HINWEIS kein Ziel uebergeben -- Benutzungspruefung uebersprungen"
else
  # Ueber LYXC austauschbar, damit die Gegenprobe moeglich ist: mit dem
  # Compiler VOR dem Fix muss diese Pruefung rot werden, sonst messe ich nicht,
  # was ich zu messen glaube.
  LYXC_BIN="${LYXC:-$ROOT/lyxc}"
  if [ ! -x "$LYXC_BIN" ]; then
    echo "$ARCH: FEHLER $LYXC_BIN fehlt -- die Benutzungspruefung braucht den Compiler"
    BENUTZT_OK=0
  else
    BT="$(mktemp -d)"
    # GEBAUT WIRD IM TEMP-VERZEICHNIS: der Import-Resolver bevorzugt .lyx aus
    # dem CWD vor .lyu aus --std-path. Im Repo gebaut wuerde die Pruefung die
    # QUELLEN nehmen und waere wertlos -- auf genau diesen Fehler bin ich beim
    # Messen von #2765 zweimal gelaufen.
    cat > "$BT/nutz.lyx" <<'LYXEOF'
import std.io;
import std.text;
fn main(): int64 {
  var s: pchar := "Baum"c;
  Print("NUTZ "); PrintInt(StrLen(s)); PrintLn("");
  return 0;
}
LYXEOF
    # #3889: Mikrocontroller. std.io ruft PrintFloat, std.text braucht alloc -- beides
    # gibt es auf arm-cm4/esp32 nicht, und eine .lyu wird GANZ uebernommen (kein
    # Wegschneiden ungenutzter Funktionen). Die Probe nimmt deshalb eine Unit ohne
    # beides und liest eine Konstante UND eine Funktion aus dem Baum.
    case "$ARCH" in
      arm_cm|xtensa)
        cat > "$BT/nutz.lyx" <<'LYXEOF'
import std.error;
fn main(): int64 {
  PrintInt(ENOENT); PrintInt(GetErrorCode(0 - 5)); PrintLn("");
  return 0;
}
LYXEOF
        ;;
    esac
    # #1294: auch hier mit Deckel. Eine Uebersetzung, die nicht zurueckkehrt
    # oder unbegrenzt alloziert, trifft sonst die ganze Maschine -- und dieser
    # Pruefer laeuft im Paketbau, nicht nur im Test.
    if ( ulimit -v "${LYXC_VM_KB:-4194304}"; cd "$BT" && timeout 300 "$LYXC_BIN" --std-path="$BAUM" $ZIEL nutz.lyx -o nutz.bin ) \
         > "$BT/nutz.log" 2>&1; then
      echo "$ARCH: Benutzung -- eine Uebersetzung gegen den Baum gelingt"
    else
      echo "$ARCH: FEHLER eine Uebersetzung GEGEN den Baum scheitert (#2765):"
      sed -n '1,4p' "$BT/nutz.log" | sed 's/^/    /'
      echo "    Der Baum ist vollstaendig und trotzdem unbrauchbar. Gebaut wurde"
      echo "    in $BT, also OHNE std/ im CWD -- es sind die .lyu, nicht die Quellen."
      BENUTZT_OK=0
    fi

    # Stufe 1b: #2765 -- ein METHODENaufruf aus dem Baum. Nur fuer die Baeume,
    # deren Code der x86-Codegen erzeugt (x86_64, x86_64_win, macosx64): dort
    # traegt die .lyu ein ELF-Objektabbild, und ohne das scheitert jeder
    # Methodenaufruf an "stammt aus einer .lyu ohne Objektcode" -- waehrend
    # Stufe 1 oben gruen bleibt, weil sie nur Builtins benutzt. Genau diese
    # Luecke hatte der win64-Baum: `import std.io;` ging, `sb.Init(64)` nicht.
    #
    # Fuer die IR-Ziele (lyxos, arm64, riscv64) ist der Weg ein anderer -- dort
    # traegt die .lyu einen IR-Abschnitt und kein ELF. Ob ein Methodenaufruf
    # daraus traegt, ist NICHT gemessen, deshalb wird es hier auch nicht
    # behauptet: die Pruefung gilt nur fuer die drei x86-Baeume.
    case "$ARCH" in
      x86_64|x86_64_win|macosx64)
        cat > "$BT/meth.lyx" <<'LYXEOF'
import std.io;
import std.string;
fn main(): int64 {
  var sb: StringBuilder := new StringBuilder();
  sb.Init(64);
  sb.Append("ab"c);
  Print("L "); PrintInt(sb.Length()); PrintLn("");
  return 0;
}
LYXEOF
        if ( ulimit -v "${LYXC_VM_KB:-4194304}"; cd "$BT" && timeout 300 "$LYXC_BIN" --std-path="$BAUM" $ZIEL meth.lyx -o meth.bin ) \
             > "$BT/meth.log" 2>&1; then
          echo "$ARCH: Benutzung -- ein Methodenaufruf aus dem Baum uebersetzt"
        else
          echo "$ARCH: FEHLER ein Methodenaufruf gegen den Baum scheitert (#2765):"
          sed -n '1,3p' "$BT/meth.log" | sed 's/^/    /'
          echo "    Stufe 1 war gruen, weil sie nur Builtins benutzt. Fehlt das"
          echo "    Objektabbild, traegt der Baum keine Rumpfe -- siehe #2766."
          BENUTZT_OK=0
        fi
        ;;
    esac

    # Stufe 2: ausfuehren. Nur auf dem eigenen Ziel moeglich.
    if [ "$ARCH" = "x86_64" ] && [ "$BENUTZT_OK" = "1" ]; then
      # Eine Klasse mit virtuellen Methoden, im WIRT mit `new` gebaut -- genau
      # die Form aus #2766. Objekte, die eine Fabrikfunktion der Unit selbst
      # erzeugt, tragen die VMT des eingebundenen Abbilds und liefen auch mit
      # dem Defekt richtig; nur `new` im Wirt faellt auf.
      cat > "$BT/lauf.lyx" <<'LYXEOF'
import std.lyxvision.tapplication;
import std.io;
fn main(): int64 {
  var a: TApplication := new TApplication();
  AppInit(a);
  AppDone(a);
  PrintLn("LAUF ok");
  return 0;
}
LYXEOF
      if ( ulimit -v "${LYXC_VM_KB:-4194304}"; cd "$BT" && timeout 300 "$LYXC_BIN" --std-path="$BAUM" lauf.lyx -o lauf.bin ) \
           > "$BT/lauf.log" 2>&1; then
        ( ulimit -v 2000000; cd "$BT" && timeout 60 ./lauf.bin ) > "$BT/lauf.out" 2>&1
        rc=$?
        if [ "$rc" -eq 0 ] && grep -q "LAUF ok" "$BT/lauf.out"; then
          echo "$ARCH: Benutzung -- ein Programm aus dem Baum LAEUFT"
        else
          echo "$ARCH: FEHLER ein Programm aus dem Baum uebersetzt, laeuft aber nicht (rc=$rc, #2766):"
          sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$BT/lauf.out" | tr -d '\r\000' \
            | grep -E 'lyxc:|Methode' | sed 's/^/    /' | head -3
          echo "    Die Namen stehen in der .lyu, der Code dahinter fehlt."
          BENUTZT_OK=0
        fi
      else
        echo "$ARCH: FEHLER die Laufprobe uebersetzt nicht:"
        sed -n '1,3p' "$BT/lauf.log" | sed 's/^/    /'
        BENUTZT_OK=0
      fi
    fi
    rm -rf "$BT"
  fi
fi

[ "$fehlt" -eq 0 ] && [ "$ueberholt" -eq 0 ] && [ "$BENUTZT_OK" -eq 1 ]
