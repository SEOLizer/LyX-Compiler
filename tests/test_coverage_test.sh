#!/usr/bin/env bash
# tests/test_coverage_test.sh — jede Testdatei muss in einem Ziel auftauchen.
#
# Der Anlass (Issue #1004): in `tests/` lagen rund 200 Dateien, die von keinem
# Make-Ziel aufgerufen wurden. Darunter waren vier Suiten, die eine
# Compiler-Regression aus PR #988 gefunden hätten — sie lief zwei PRs lang
# unbemerkt, weil die Tests nicht liefen.
#
# Ein Test, der nicht läuft, ist schlimmer als kein Test: er erweckt den
# Eindruck einer Absicherung, die es nicht gibt. Dieselbe Falle gab es schon
# zweimal — `examples/thread_test.lyx` meldete „All tests passed!", ohne je
# einen Thread zu starten (#992), und zwei Suiten fehlten im Ziel, weshalb ein
# Stale-Binary-Drift durchging (PR #841).
#
# Der zweite Anlass (Issue #1112): diese Prüfung selbst sah nur `tests/*.sh`
# und `tests/*.lyx` — flach. Die 621 Dateien in den Unterverzeichnissen waren
# für sie unsichtbar, und sie meldete trotzdem „alle Testdateien sind
# zugeordnet". Eine Abdeckungsprüfung, die nicht überall hinsieht, meldet
# Vollständigkeit über den Ausschnitt, den sie kennt — und sieht dabei genauso
# grün aus wie eine vollständige. Gesucht wird deshalb rekursiv.
#
# Zugeordnet ist eine Datei, wenn eine der vier Aussagen gilt:
#   1. Das Makefile nennt sie beim Namen.
#   2. Sie steht in einer der Suite-Listen `tests/suite-*.txt`.
#   3. Sie steht in `tests/known-red.txt` — läuft also mit, ist bekannt rot und
#      trägt ein Issue.
#   4. Sie liegt unter einem Verzeichnis, das ein Runner vollständig abläuft,
#      und dieser Runner hängt an einem Make-Ziel. Beides wird hier geprüft:
#      ein Runner, der aus dem Makefile verschwindet, macht sein Verzeichnis
#      wieder unzugeordnet — sonst wäre genau die Lücke zurück, die #1112 war.
#   5. Sie steht in einer der Läuferlisten `tests/liste-*.txt`, und
#      `tests/run_parallel.sh` hängt an einem Make-Ziel. Seit 1.2.56C steht das
#      Ziel `test` nicht mehr als 1328-zeiliges Rezept im Makefile, sondern als
#      zwei eingecheckte Listen — die 668 Testnamen sind damit aus dem Makefile
#      verschwunden, ohne dass ein Test aufgehört hätte zu laufen. Geprüft wird
#      hier dasselbe wie bei Aussage 4: fällt der Läufer aus dem Makefile, sind
#      alle 668 wieder unzugeordnet.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Dateien, die keine Tests sind. Pfad relativ zu tests/.
is_exempt() {
  case "$1" in
    ppas.sh)                 return 0 ;;  # Artefakt des FPC-Assemblers
    win_ci/*)                return 0 ;;  # #4192/#3290/#3324: Pruefprogramme fuer echtes
                                          # Windows, gefahren von .github/workflows/windows.yml;
                                          # lokal: tests/win_lauf_ci_4192_test.sh.
    run_lyx_tests.sh)        return 0 ;;  # Runner fuer tests/lyx/
    run_lyx_suite.sh)        return 0 ;;  # Runner der Suiten
    run_snapshot_tests.sh)   return 0 ;;  # Runner fuer tests/snapshot/
    run_external_compile.sh) return 0 ;;  # Runner der externen Suite
    test_coverage_test.sh)   return 0 ;;  # dieses Skript
    ressourcen/*.lyx)        return 0 ;;  # #3509: Vorlagen mit @N@, erst
                                          # tools/ressourcen.sh macht daraus
                                          # ein Programm (ressourcen_test.sh).
    cloud_3331_3349.lyx)     return 0 ;;  # #3331/#3349: Pruefprogramm, vom Shell-Test
                                          # tests/cloud_3331_3349_test.sh gefahren. Keine
                                          # Suite: der Suite-Runner urteilt nur nach der
                                          # Ausgabe und sah ohne Server gruen aus.
    wasm/vektorprobe.lyx)    return 0 ;;  # #2121: das wasm-PRUEFMODUL der
                                          # Vektorabnahme, kein Test. Es traegt
                                          # nur exportierte Funktionen fuer den
                                          # Wirt; allein ausgefuehrt hat sein
                                          # main nichts zu melden. Uebersetzt
                                          # und ausgefuehrt wird es von
                                          # tests/wasm32_vektoren_2121_test.sh,
                                          # das im test-Ziel haengt.
    mutation_korpus/*.lyx)   return 0 ;;  # #3504: Uebersetzungskorpus von tools/lint_mutation.sh,
                                          # gelesen von tools/lint_mutation.sh, at_if_ausdruecke_3504 und konstanten_operatoren_3504.
    lint-golden/*.lyx|lint-golden-ln2b/*.lyx)       return 0 ;;  # #3409: Pruefmuster mit Zeilenmarken,
                                          # kein Test. tests/linter_golden_3409_test.sh
                                          # liest jede Datei und vergleicht die
                                          # Meldungen des Linters mit den Marken
                                          # am Zeilenende (liste-parallel.txt).
    data/ns/eins.lyx)        return 0 ;;  # #1262: Pruefdaten, kein Test. Zwei
    data/ns/zwei.lyx)        return 0 ;;  # Units mit gleichnamigen Funktionen,
                                          # die import_namensraum_test.sh
                                          # importiert — allein uebersetzt
                                          # haetten sie kein main und nichts
                                          # zu melden.
    data/runde12/m/a.lyx)    return 0 ;;  # #1655: Pruefdaten, kein Test. Vier
    data/runde12/m/b.lyx)    return 0 ;;  # Units mit je einer gleichnamigen
    data/runde12/n/a.lyx)    return 0 ;;  # PRIVATEN Funktion, die
    data/runde12/n/b.lyx)    return 0 ;;  # stille_fehlfunktion_runde12_test.sh
                                          # in beiden Import-Reihenfolgen
                                          # einbindet — allein uebersetzt haben
                                          # sie kein main.
    data/runde12/q/a.lyx)    return 0 ;;  # #1655: dasselbe eine Ebene tiefer —
    data/runde12/q/b.lyx)    return 0 ;;  # geschachtelte private Funktionen.
    data/runde13/enums.lyx)  return 0 ;;  # #1647: Pruefdaten — eine importierte
                                          # Unit mit Enum, kein Test.
    data/runde14/argsum.c)   return 0 ;;  # #1640: C-Quelle der Testbibliothek
                                          # fuer den FFI-Nachweis, kein Test.
    data/runde16/basis.lyx)  return 0 ;;  # #1666: importierte Basisklasse als
                                          # Pruefdaten, kein Test.
    data/runde17/ctrl.lyx)   return 0 ;;  # #1670: importierte Klassen als
                                          # Pruefdaten, kein Test.
    data/erbfeld/main.lyx)      return 0 ;;  # #1985: Pruefdaten, kein Test. Eine
    data/erbfeld/rp/basis.lyx)  return 0 ;;  # Basisklasse in eigener Unit und
                                          # zwei Ableitungen, die
                                          # erbfeld_ir_test.sh auf drei Zielen
                                          # ausfuehrt. basis hat kein main.
    # #2447: rp/a.lyx stand nur im Kommentar darunter, nicht als Eintrag. Es
    # galt trotzdem als abgedeckt, weil die Pruefung den Dateinamen UNGEANKERT
    # im Makefile sucht: "a.lyx" ist als Regex "a" + ein beliebiges Zeichen +
    # "lyx" und traf irgendeine Zeile, die mit #2447 wegfiel. Die Luecke war
    # also die ganze Zeit da und nur verdeckt.
    # #2451: Pruefdaten fuer tests/dce_ir_import_test.sh, keine Tests. helfer.lyx
    # ist eine Unit ohne main; prog.lyx und prog_gross.lyx sind zwei
    # Verbraucher, die der Test gegeneinander haelt (gleicher Wert, aber
    # unterschiedlich viel benutzt -- daran wird gemessen, dass Unerreichbares
    # wegfaellt).
    data/dce2451/dce2451/helfer.lyx) return 0 ;;
    data/dce2451/prog.lyx)           return 0 ;;
    data/dce2451/prog_gross.lyx)     return 0 ;;
    data/erbevmt/rp/a.lyx)   return 0 ;;  # #1998: Ableitung ohne main, von
                                          # erbe_vmt_ir_test.sh mitgenutzt.
    data/erbevmt/main.lyx)   return 0 ;;  # #1998: Pruefdaten, kein Test. Eine
                                          # Basis mit VIRTUELLER Methode in
                                          # eigener Unit; erst die VMT und die
                                          # Modulgrenze zusammen erzeugten den
                                          # Layoutversatz. erbe_vmt_ir_test.sh
                                          # uebersetzt und fuehrt sie auf drei
                                          # Zielen aus (rp/a.lyx hat kein main).
    data/erbe/main.lyx)      return 0 ;;  # #1976: Pruefdaten, kein Test. Eine
    data/erbe/rp/basis.lyx)  return 0 ;;  # zweistufige Vererbung ueber ZWEI
    data/erbe/rp/mitte.lyx)  return 0 ;;  # Modulgrenzen, die erbe_ir_test.sh
                                          # auf drei Zielen uebersetzt und
                                          # ausfuehrt. basis/mitte haben kein
                                          # main; main.lyx allein uebersetzt
                                          # braucht die beiden ueber -I.
    part_test.lyx)           return 0 ;;  # std.fs.part: braucht zwei Abbilder
                                          # (GPT und MBR) als Argumente, die
                                          # tests/part_test.sh mit sgdisk und
                                          # sfdisk anlegt und mit echten
                                          # Dateisystemen bestueckt.
    ntfs_test.lyx)           return 0 ;;  # std.fs.ntfs: braucht Abbild UND
                                          # Namensliste als Argumente, beide
                                          # von tests/ntfs_test.sh erzeugt
                                          # (mkntfs/ntfscp/ntfsls).
    ext4_test.lyx)           return 0 ;;  # std.fs.ext4: wie fat_test.lyx —
                                          # braucht ein Abbild als Argument,
                                          # das tests/ext4_test.sh mit
                                          # mkfs.ext4 anlegt, mit debugfs
                                          # befuellt und von e2fsck pruefen
                                          # laesst.
    exfat_test.lyx)          return 0 ;;  # std.fs.exfat: wie fat_test.lyx —
                                          # braucht ein Abbild als Argument,
                                          # das tests/exfat_test.sh erst mit
                                          # mkfs.exfat anlegt, befuellt und von
                                          # fsck.exfat pruefen laesst.
    lib/exfat_fuellen.py)    return 0 ;;  # Befuellskript fuer exfat_test.sh,
                                          # kein Test — es gibt fuer exFAT kein
                                          # mtools-Gegenstueck.
    fat_test.lyx)            return 0 ;;  # std.fs.fat: braucht ein Abbild-
                                          # verzeichnis als Argument und wird
                                          # deshalb von tests/fat_test.sh
                                          # aufgerufen, das die Abbilder erst
                                          # mit mkfs.vfat erzeugt. Allein
                                          # gestartet haette es nichts zu lesen.
                                          # Der Runner haengt am `test`-Ziel.
    lib/qemu.sh)             return 0 ;;  # #2048: Bibliothek, kein Test — sucht
                                          # den Emulator unter beiden Paketnamen;
                                          # geprueft von qemu_name_test.sh
    lib/paket_pfad.sh)       return 0 ;;  # #2499: Bibliothek, kein Test — gibt
                                          # den Pfad der Vorkompilate je
                                          # Architektur; geprueft wird sie
                                          # mittelbar durch jeden Test, der
                                          # sie einbindet (arch_ablage_2499,
                                          # paket_ohne_quellen,
                                          # paket_lyu_vollstaendig).
    lib/lyxc_guard.sh)       return 0 ;;  # #1294: Bibliothek, kein Test — wird
                                          # von den Scripts eingebunden und vom
                                          # Waechter lyxc_guard_coverage_test.sh
                                          # selbst geprueft
    lib/lastwache.sh)        return 0 ;;  # #2666: Bibliothek, kein Test — meldet,
                                          # ob die Maschine ruhig genug fuer eine
                                          # Zeitmessung ist; geprueft vom Waechter
                                          # lastwache_abdeckung_2666_test.sh
    lib/vektorzahl.sh)       return 0 ;;  # #2335: Bibliothek, kein Test — zaehlt
                                          # Vektorbefehle ueber Befehlsgrenzen fuer
                                          # autovektor_2194/vektor_hilfsindex_2334/
                                          # vektor_reduktion_2335
    pqc_kat_mlkem_test.lyx|pqc_kat_mldsa_test.lyx|pqc_kat_slhdsa_test.lyx|pqc_slhdsa_voll_test.lyx)
                             return 0 ;;  # #3023/#3026: von pqc_kat_test.sh
                                          # uebersetzt und ausgefuehrt
    pqc_interop_helfer.lyx)  return 0 ;;  # #3024: Gegenstelle von
                                          # pqc_interop_openssl_test.sh
    lib/pqc_kat.lyx)         return 0 ;;  # Bibliothek der PQC-Vektortests
    *)                       return 1 ;;
  esac
}

# Verzeichnisse, die ein Runner vollstaendig ablaeuft: <verzeichnis>|<runner>
# Der Runner muss (a) das Verzeichnis selbst nennen und (b) im Makefile
# aufgerufen werden — beides wird unten geprueft.
DIR_RUNNERS="lyx|tests/run_lyx_tests.sh
fdc|tests/fdc_matrix_test.sh
snapshot|tests/run_snapshot_tests.sh
lyx-units-fuzz|tests/lyx_units_fuzz_test.sh
fma_2403|tests/fma_2403_test.sh
memcpy_2353|tests/memcpy_2353_test.sh
sha_ni_2391|tests/sha_ni_2391_test.sh
vektor_suche_2360|tests/vektor_suche_2360_test.sh
semarti|tests/semarti_mvp_test.sh
semarti/attr|tests/semarti_attribut_test.sh
record_2421|tests/record_2421_test.sh
differenz|tests/differenz_test.sh
lyxref|tests/lyxref_f64_test.sh
lyxref/modul|tests/lyxref_modul_test.sh
emi|tests/emi_test.sh
kombi|tests/kombi_test.sh
kombi/bekannt|tests/kombi_test.sh
kombi/einheiten|tests/kombi_test.sh
archiv|tests/archiv_lesen_3905_test.sh"

covered_dirs=""
# Aussage 5: die Laeuferlisten zaehlen nur, solange ihr Laeufer gefahren wird.
# Ohne diese Pruefung waere die Lagerung in einer Liste ein Freibrief: 668 Tests
# gaelten als zugeordnet, auch wenn das Ziel `test` sie nicht mehr aufruft.
LISTEN_RUNNER="tests/run_parallel.sh"
listen_ok=0
if [ -f "$ROOT/$LISTEN_RUNNER" ] && grep -q "$LISTEN_RUNNER" "$ROOT/Makefile"; then
  listen_ok=1
fi

# Der Heuhaufen, in dem "wird beim Namen genannt" gesucht wird: das Makefile
# und -- solange der Laeufer am Ziel haengt -- jedes Skript, das in einer
# Laeuferliste steht. Grund: die 26 Pruefungen, die bis 1.2.56C als
# `./lyxc tests/X.lyx -o /tmp/...` IM REZEPT standen, stehen jetzt in
# tests/inline_pruefungen_test.sh. Ihre .lyx-Quellen laufen also weiter, nur
# nennt sie nicht mehr das Makefile, sondern ein Skript, das selbst zugeordnet
# ist. Dasselbe gilt fuer die Verzeichnis-Runner aus DIR_RUNNERS.
HEUHAUFEN="$(mktemp "${TMPDIR:-/tmp}/abdeckung-XXXXXX")"
trap 'rm -f "$HEUHAUFEN"' EXIT
cat "$ROOT/Makefile" > "$HEUHAUFEN"
if [ "$listen_ok" -eq 1 ]; then
  cat "$ROOT"/tests/liste-*.txt >> "$HEUHAUFEN"
  # #2779: Die Zeit- und Taktmessungen stehen in tests/messung-tests.txt und
  # werden von `make test-messung` gefahren -- seit #2779 NUR von dort, weil
  # sie vorher zusaetzlich in tests/liste-seriell.txt standen und damit zweimal
  # beurteilt wurden. Die Datei heisst absichtlich nicht liste-*.txt (dieses
  # Schema gehoert dem parallelen Laeufer), muss hier also eigens genannt
  # werden -- sonst gelten neun Messungen als "in keinem Ziel".
  [ -f "$ROOT/tests/messung-tests.txt" ] && cat "$ROOT/tests/messung-tests.txt" >> "$HEUHAUFEN"
  while IFS= read -r eintrag; do
    case "$eintrag" in ''|\#*) continue ;; esac
    skript="${eintrag%%	*}"; skript="${skript%% *}"
    [ -f "$ROOT/$skript" ] && cat "$ROOT/$skript" >> "$HEUHAUFEN"
  done < <(cat "$ROOT"/tests/liste-*.txt)
fi

runner_problems=""
if [ "$listen_ok" -eq 0 ]; then
  runner_problems="$runner_problems
    $LISTEN_RUNNER haengt an keinem Make-Ziel (oder fehlt) — die Tests aus
    tests/liste-*.txt laufen damit nirgends"
fi
while IFS='|' read -r dir runner; do
  [ -z "$dir" ] && continue
  if [ ! -f "$ROOT/$runner" ]; then
    runner_problems="$runner_problems
    $runner fehlt (deckt tests/$dir/ ab)"
    continue
  fi
  if ! grep -q "tests/$dir" "$ROOT/$runner"; then
    runner_problems="$runner_problems
    $runner nennt tests/$dir nicht mehr — laeuft er das Verzeichnis noch ab?"
    continue
  fi
  if ! grep -q "$runner" "$HEUHAUFEN"; then
    runner_problems="$runner_problems
    $runner haengt an keinem Make-Ziel und steht in keiner gefahrenen Liste —
    tests/$dir/ laeuft damit nirgends"
    continue
  fi
  covered_dirs="$covered_dirs $dir"
done <<EOF
$DIR_RUNNERS
EOF

is_dir_covered() {
  for d in $covered_dirs; do
    case "$1" in "$d"/*) return 0 ;; esac
  done
  return 1
}

# known-red.txt einlesen. Jeder Eintrag braucht ein Issue: die Abschnitts-
# ueberschrift darueber muss eine Nummer der Form #1234 tragen. Ohne diese
# Regel wird die Liste zur Ablage fuer alles, was gerade stoert.
KNOWN_RED_FILE="$ROOT/tests/known-red.txt"
known_red_paths=""
known_red_no_issue=""
if [ -f "$KNOWN_RED_FILE" ]; then
  section_issue=""
  while IFS= read -r line; do
    case "$line" in
      \#*|"") case "$line" in *\#[0-9][0-9][0-9]*) section_issue="$line" ;; esac; continue ;;
    esac
    entry="${line%%#*}"
    entry="$(printf '%s' "$entry" | sed -e 's/[[:space:]]*$//' -e 's/[[:space:]]*!flaky$//')"
    [ -z "$entry" ] && continue
    known_red_paths="$known_red_paths
$entry"
    [ -z "$section_issue" ] && known_red_no_issue="$known_red_no_issue $entry"
  done < "$KNOWN_RED_FILE"
fi

is_known_red() {
  printf '%s\n' "$known_red_paths" | grep -qxF "$1"
}

missing=""
count=0

while IFS= read -r f; do
  rel="${f#"$ROOT"/tests/}"
  is_exempt "$rel" && continue
  count=$((count+1))

  is_dir_covered "$rel" && continue
  is_known_red "tests/$rel" && continue

  b="$(basename "$rel")"
  grep -q "$b" "$HEUHAUFEN" && continue
  # Suite-Listen: Pfad relativ zu tests/ ohne Endung, am Zeilenanfang,
  # evtl. mit Optionen oder Kommentar dahinter.
  stem="${rel%.*}"
  grep -qE "^$stem([[:space:]]|$)" "$ROOT"/tests/suite-*.txt 2>/dev/null && continue
  # Laeuferlisten: voller Pfad ab tests/, am Zeilenanfang, dahinter ein
  # Tabulator mit Beschriftung bzw. Grund oder das Zeilenende.
  if [ "$listen_ok" -eq 1 ]; then
    grep -qE "^tests/$rel([[:space:]]|$)" "$ROOT"/tests/liste-*.txt 2>/dev/null && continue
  fi

  missing="$missing $rel"
done <<EOF
$(find "$ROOT/tests" \( -name '*.sh' -o -name '*.lyx' \) | sort)
EOF

rc=0

if [ -n "$runner_problems" ]; then
  echo "FAIL Verzeichnis-Runner nicht mehr verdrahtet:$runner_problems"
  echo
  rc=1
fi

if [ -n "$known_red_no_issue" ]; then
  echo "FAIL Eintraege in tests/known-red.txt ohne Issue-Nummer im Abschnitt:"
  for m in $known_red_no_issue; do echo "    $m"; done
  echo
  rc=1
fi

if [ -n "$missing" ]; then
  n=$(echo $missing | wc -w)
  echo "FAIL $n Testdatei(en) in keinem Ziel und in keiner Suite-Liste:"
  for m in $missing; do echo "    $m"; done
  echo
  echo "Entweder ins Makefile aufnehmen, in eine der Listen tests/suite-*.txt"
  echo "eintragen (Pfad relativ zu tests/, ohne Endung), bei bekanntem Defekt"
  echo "mit Issue in tests/known-red.txt fuehren — oder, wenn es kein Test ist,"
  echo "in is_exempt() dieses Skripts vermerken."
  rc=1
fi

[ "$rc" -ne 0 ] && exit 1

echo "PASS alle $count Testdateien sind einem Ziel, einer Suite oder einem Runner zugeordnet"
