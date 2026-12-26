#!/usr/bin/env bash
# tests/dec_lyxos_test.sh — #3700: @decision(exact) fuer --target=lyxos.
# 1. am Erzeugnis: die markierte Bedingung ist byteweise `raw >= 203` von Hand;
# 2. im Gast (Kopie des LyxOS-Abbilds unter QEMU, Aufbau wie
#    lyxos_geraet_2599_test.sh): Vollraster 2001 x 2001 je Profil (precision 53,
#    adaptiv, fixed 32/19) und die weiten Grenzen in EINEM Boot.
# SKIP im Protokoll: die Geraetevoraussetzung fehlt -- der Gastteil ist dann KEIN Nachweis.
cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
LYXC="${LYXC:-./lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/${LYXC#./}";; esac
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
ende() { echo ""; echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" = "0" ] || exit 1; exit 0; }   # fehlt das Geraet, steht SKIP im Protokoll
skip() { SKIP_GRUND="$1"; echo "SKIP: $1"; ende; }

# ── Am Erzeugnis, ohne Geraet ─────────────────────────────────────────────
E="$(mktemp -d)"
for f in 'a|@decision(exact)|degrees(raw) >= 20.3' 'b||raw >= 203' 'c||degrees(raw) >= 20.3'; do
  IFS='|' read -r n m bed <<<"$f"
  cat > "$E/$n.lyx" <<LYX
type Raw = int64 range -1000..1000;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: precision, bits: 53)
fn degrees(raw: Raw): f64 { var x: num := raw as num; return (x / 10) as f64; }
fn pruefe(v: int64): int64 { var raw: Raw := v; $m if ($bed) { return 1; } return 0; }
fn main(): int64 { return pruefe(203); }
LYX
  "$LYXC" --target=lyxos --std-path="$ROOT" "$E/$n.lyx" -o "$E/$n.lbf" > "$E/$n.log" 2>&1
done
# Ab Byte 256: davor steht der LBF-Kopf mit Pruefsummen ueber den QUELLTEXT
# (schon ein Kommentar aendert sie).
rumpf() { tail -c +257 "$1"; }
if [ -s "$E/a.lbf" ] && cmp -s <(rumpf "$E/a.lbf") <(rumpf "$E/b.lbf"); then ok "Erzeugnis byteweise wie 'raw >= 203'"; else no "Erzeugnis" "$(grep -m1 -E 'error|DEC' "$E/a.log")"; fi
if [ -s "$E/c.lbf" ] && ! cmp -s <(rumpf "$E/a.lbf") <(rumpf "$E/c.lbf"); then ok "der f64-Vergleich ist ein anderes Erzeugnis"; else no "Gegenprobe Erzeugnis"; fi
rm -rf "$E"

# ── Voraussetzungen: jede einzeln benannt ─────────────────────────────────
# Ein SKIP, der nicht sagt WAS fehlt, kostet beim naechsten Mal dieselbe
# Suche von vorn.
[ -x "$LYXC" ] || skip "kein $LYXC -- make bootstrap"
command -v qemu-system-x86_64 >/dev/null 2>&1 || skip "qemu-system-x86_64 fehlt"
command -v mcopy >/dev/null 2>&1 || skip "mcopy fehlt (Paket mtools)"

LYXOS_REPO="${LYXOS_REPO:-$HOME/PhpstormProjects/lyx-os}"
DISK_ORIG="$LYXOS_REPO/bootloader/lyx_boot.img"
DATA_ORIG="$LYXOS_REPO/bootloader/data.img"
[ -r "$DISK_ORIG" ] || skip "kein LyxOS-Abbild unter $DISK_ORIG (LYXOS_REPO setzen)"
[ -r "$DATA_ORIG" ] || skip "keine data.img neben dem Abbild"

OVMF_CODE=""
for d in /usr/share/OVMF /usr/share/ovmf /usr/share/qemu; do
  for n in OVMF_CODE_4M.fd OVMF_CODE.fd ovmf/OVMF_CODE.fd; do
    [ -r "$d/$n" ] && [ -z "$OVMF_CODE" ] && OVMF_CODE="$d/$n"
  done
done
[ -n "$OVMF_CODE" ] || skip "keine OVMF-Firmware gefunden (Paket ovmf)"
OVMF_VARS="$(dirname "$OVMF_CODE")/$(basename "$OVMF_CODE" | sed 's/CODE/VARS/')"
[ -r "$OVMF_VARS" ] || skip "OVMF_VARS neben $OVMF_CODE fehlt"

# Das Abbild ist 544 MB, data.img 64 MB. Auf /tmp liegt eine NUTZERWEITE
# Quota, die `df` nicht zeigt und die sich mit den Nachbarsitzungen teilt --
# darum wird der Platz GETASTET und nicht gerechnet.
TMP="$(mktemp -d)" || skip "kein Kratzverzeichnis"
# #3788: ein roter Lauf hebt serielle Ausgaben, QEMU-/Bauprotokolle und die
# Nutzlasten auf (ohne die Abbilder); vorher loeschte der Trap alles.
beleg_und_raeumen() {
  if [ "$FAIL" != "0" ]; then
    local ziel="${LYXOS_GERAET_BELEG:-$ROOT/build/dec-lyxos-fehl}/$(date +%Y%m%d-%H%M%S)-$$"
    mkdir -p "$ziel" && cp "$TMP"/*.txt "$TMP"/*.log "$TMP"/*.lbf "$ziel"/ 2>/dev/null
    echo "Belege: $ziel"
  fi
  rm -rf "$TMP"
}
trap beleg_und_raeumen EXIT
if ! dd if=/dev/zero of="$TMP/platz" bs=1M count=700 status=none 2>/dev/null; then
  rm -f "$TMP/platz"
  skip "weniger als 700 MB Luft -- das Abbild (544 MB) plus data.img (64 MB) passt nicht"
fi
rm -f "$TMP/platz"

# ── Ein Lauf auf dem Geraet ───────────────────────────────────────────────
# fahre <lbf> <serial-ziel> <schlussmarke> -> rc von QEMU (124 = von uns beendet)
#
# Das Abbild wird JE LAUF frisch aus dem Original kopiert: der erste Boot
# schreibt hinein (Variablen, Zeitstempel), und ein zweiter Lauf auf dem
# benutzten Abbild wuerde messen, was der erste hinterlassen hat.
fahre() {
  local lbf="$1" ziel="$2" marke="$3" q i
  cp "$DISK_ORIG" "$TMP/disk.img" || return 90
  cp "$OVMF_VARS" "$TMP/vars.fd"  || return 91
  mcopy -o -i "$TMP/disk.img@@1048576" "$lbf" ::/vega.elf 2>"$TMP/mcopy.log" || return 92
  [ "$(mtype -i "$TMP/disk.img@@1048576" ::/vega.elf 2>/dev/null | head -c4)" = "LYX!" ] || return 93
  : > "$ziel"
  # #3788: -smp 1. Der LyxOS-Kern serialisiert die serielle Leitung nicht
  # zwischen den Kernen: mit -smp 4 mischten sich die Meldungen der Nebenkerne
  # zeichenweise in die Marken (5 von 12 Laeufen Start- oder Endmarke zerrissen,
  # mit -smp 1 0 von 13). Dieser Test misst Uebersetzer und Lader, nicht SMP.
  timeout "$GRENZE" qemu-system-x86_64 \
      $KVM -smp 1 -machine pc -m 512M \
      -drive if=pflash,format=raw,unit=0,file="$OVMF_CODE",readonly=on \
      -drive if=pflash,format=raw,unit=1,file="$TMP/vars.fd" \
      -drive file="$TMP/disk.img",format=raw,if=ide,index=0 \
      -drive file="$TMP/data.img",format=raw,if=ide,index=1 \
      -display none -serial "file:$ziel" -no-reboot \
      >"$TMP/qemu.log" 2>&1 &
  q=$!
  # Die Maschine laeuft nach dem Programm weiter: an der Schlussmarke beenden,
  # statt den Zeitdeckel abzusitzen.
  while kill -0 "$q" 2>/dev/null; do
    if grep -q "$marke" "$ziel" || lyxos_kvm_defekt "$TMP/qemu.log"; then
      sleep 2; kill "$q" 2>/dev/null; wait "$q"; break
    fi
    sleep 1
  done
  wait "$q"; i=$?
  # #4118: versagt KVM, lief die vCPU nie -- mit TCG wiederholen.
  if lyxos_kvm_defekt "$TMP/qemu.log"; then
    case "$KVM" in
      *kvm*) echo "hinweis: KVM gestoert ($(grep -m1 KVM "$TMP/qemu.log")) -- Wiederholung mit TCG"
             tcg; fahre "$@"; return $? ;;
      *) return 95 ;;
    esac
  fi
  [ "$i" = 143 ] && i=124
  return "$i"
}

# KVM wenn moeglich. TCG braucht laenger: gemessen 380 s bis zum Desktop bei
# Last 33.
tcg() { KVM="-accel tcg -cpu max"; GRENZE="${LYXOS_GERAET_GRENZE:-1800}"; }
. tests/lib/lyxos_kvm.sh
if lyxos_kvm_nutzbar; then KVM="-enable-kvm -cpu host"; GRENZE="${LYXOS_GERAET_GRENZE:-300}"; else tcg; echo "hinweis: ohne KVM (TCG)"; fi
cp "$DATA_ORIG" "$TMP/data.img" || { no "data.img kopieren" "fehlgeschlagen"; ende; }

lauf_ok() { [ "$1" = "124" ] || [ "$1" = "0" ]; }
python3 -I tests/lib/dec_erzeuge.py geraet "$TMP/g.lyx"
if ! "$LYXC" --target=lyxos --std-path="$ROOT" "$TMP/g.lyx" -o "$TMP/g.lbf" >"$TMP/bau.log" 2>&1; then
  no "Geraeteprogramm uebersetzt nicht" "$(grep -m1 -E 'error|DEC|NUM' "$TMP/bau.log")"; ende
fi
fahre "$TMP/g.lbf" "$TMP/s.txt" 'DEC-ENDE'; RC=$?
lauf_ok "$RC" || no "QEMU" "rc=$RC -- $(tail -2 "$TMP/qemu.log" | tr '\n' ' ')"
for z in 'DEC-RASTER0 4004001 0' 'DEC-RASTER1 4004001 0' 'DEC-RASTER2 4004001 0' 'DEC-QUAD 30 0' \
         'DEC-WEIT 000000 000000 001000 001000 101000 111000 111100 011001' 'DEC-ENDE'; do
  if grep -qF "$z" "$TMP/s.txt"; then ok "Gast: $z"; else no "Gast: $z" "$(grep -m6 -E 'DEC-|panic' "$TMP/s.txt" | tr '\n' ' ')"; fi
done

ende
