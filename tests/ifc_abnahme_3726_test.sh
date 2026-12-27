#!/usr/bin/env bash
# #3726: Abnahme Stufe 3 -- Demo §18 (Ablage in nicht freigegebenem
# Speicherprofil wird abgelehnt) und Plattformmatrix (docs/ifc-broker.md).
# Laufzeitkontrollen gelten nur dort als nachgewiesen, wo dieser Test sie
# AUSFUEHRT. Nur synthetische Daten.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0

if [ ! -e /lib/x86_64-linux-gnu/libsqlite3.so.0 ] && [ ! -e /usr/lib/x86_64-linux-gnu/libsqlite3.so.0 ]; then
  echo "HINWEIS libsqlite3.so.0 fehlt: kein Laufzeitnachweis"; exit 0
fi

cat > "$TMP/demo.lyx" <<'EOF'
import std.alloc;
import std.string;
import std.flow.broker;

pub fn main(argc: int64, argv: pchar): int64 {
  var a: int64 := argv as int64;
  var key: pchar := "synthetischer-schluessel-0123456789"c;
  var h: int64 := BrokerOpen(peek64(a + 8) as pchar, peek64(a + 16) as pchar, peek64(a + 24) as pchar,
                             key as int64, StrLen(key), key as int64, StrLen(key));
  if (h == 0) { return 1; }
  BrokerUhr(h, 1800000000);
  var ctx: pchar := BrokerKontext(key as int64, StrLen(key), "support"c, 1800000600);
  BrokerSweep(h);
  PrintStr("ablage "c); PrintInt(BrokerStore(h, ctx, "kunde-1"c, "kunde"c, "Erika Musterfrau (synthetisch)"c)); PrintStr("\n"c);
  return 0;
}
EOF

printf 'policy kunde region=eu purpose=support days=30\nsweep interval=86400\nbackend frei.db primary=eu replicas=none backups=eu\nbackend fremd.db primary=us replicas=none backups=us\n' > "$TMP/policy"

bau() { timeout 200 "$LYXC" "$TMP/demo.lyx" -o "$TMP/demo_$1" --std-path="$ROOT/std" --target="$1" > "$TMP/bau_$1.log" 2>&1; }

if ! bau linux; then echo "FAIL bau linux"; grep -i error "$TMP/bau_linux.log"; exit 1; fi
for db in frei fremd; do
  (ulimit -v 2000000; timeout 30 "$TMP/demo_linux" "$TMP/policy" "$TMP/$db.db" "$TMP/buch_$db.db") > "$TMP/$db.out" 2> "$TMP/$db.err"
done
if grep -qxF 'ablage 0' "$TMP/frei.out"; then echo "PASS demo_freigegeben"; else echo "FAIL demo_freigegeben"; cat "$TMP/frei.out"; FAIL=1; fi
if grep -qxF 'ablage 103' "$TMP/fremd.out" && ! grep -q Musterfrau "$TMP/fremd.out" && ! grep -aq Musterfrau "$TMP/fremd.db"; then
  echo "PASS demo_abgelehnt"
else
  echo "FAIL demo_abgelehnt"; cat "$TMP/fremd.out"; FAIL=1
fi
echo "PLATTFORM linux-x86_64 nachgewiesen (gebaut und ausgefuehrt)"

# Uebrige Ziele: Stand nur melden. Ohne Ausfuehrung kein Nachweis.
for t in arm64 riscv win64 macosx64 macos-arm64 android-arm64 android-x86_64 esp32 lyxos lyxos-kernel wasm32; do
  if bau "$t"; then
    echo "HINWEIS $t: baut, nicht ausgefuehrt (kein Ziel-libsqlite3) -- nicht nachgewiesen"
  else
    echo "HINWEIS $t: baut nicht -- nicht nachgewiesen: $(grep -m1 -i '^error' "$TMP/bau_$t.log")"
  fi
done

exit $FAIL
