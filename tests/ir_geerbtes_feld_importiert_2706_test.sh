#!/usr/bin/env bash
# #2706: Auf den IR-Zielen war ein GEERBTES Feld, dessen Typ eine Klasse aus
# einer importierten Unit ist, nicht aufloesbar, sobald man ein Feld DIESER
# Klasse liest:
#
#   error: #2134 [IR]: Feld nicht aufloesbar (Typ der Basis unbekannt): Length
#
# Es braucht BEIDES zugleich: Vererbung UND eine Basis aus einer anderen Unit.
# Eine Stufe genuegt. x86_64 uebersetzte denselben Quelltext.
#
# Ursache: _fieldTypeNodeIn lief die extends-Kette ueber _findTypeDecl, und das
# sieht nur die gerade gesetzte Knotentabelle. An der ersten importierten Basis
# endete die Kette, und das geerbte Feld galt als nicht vorhanden. Dieselbe
# Modulgrenze wie #1976 (_resolveMethodIdx), #1985 (_layoutKern) und #1998
# (_hasVmt) -- die vier Stellen muessen uebereinstimmen.
#
# GEMESSEN WIRD DER WERT, nicht das Uebersetzen: ein falscher Feldversatz liest
# auch gern eine 0 und sieht dann richtig aus. Darum drei Felder mit drei
# unterscheidbaren Werten vor, in und hinter dem gesuchten -- wer den Versatz
# verschiebt, liest 11 oder 22 statt 4711.
#
# arm64 und riscv64 gehen denselben IR-Weg wie lyxos. Das Issue wurde auf
# lyxos gemeldet; lyxos laeuft hier nicht (es braucht den Kernel), also wird
# dort das Uebersetzen geprueft und das VERHALTEN auf den beiden Zielen, die
# unter qemu laufen.
set -u
cd "$(dirname "$0")/.."
ROOT="$PWD"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
[ -x "$LYXC" ] || { echo "SKIP kein ./lyxc"; exit 0; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }

# #2048: die Emulatoren heissen je nach Paket qemu-aarch64 oder
# qemu-aarch64-static. Die Suche steht EINMAL in lib/qemu.sh — von Hand
# gesucht kannten zwoelf Skripte nur den alten Namen und blieben still gruen,
# ohne die Wirkung zu messen.
. "$(dirname "$0")/lib/qemu.sh"   # #2048

cat > "$TMP/buf.lyx" <<'LYX'
unit buf;
pub type TBuf = class {
  Vorn: int64;
  Length: int64;
  Hinten: int64;
  fn Init(): void { self.Vorn := 11; self.Length := 4711; self.Hinten := 22; }
}
LYX

cat > "$TMP/base.lyx" <<'LYX'
unit base;
import buf;
pub type TBase = class {
  Text: TBuf;
  fn Init(): void { self.Text := new TBuf(); }
}
LYX

# `Text` ist in der IMPORTIERTEN Basis deklariert, sein Typ steht in einer
# DRITTEN Unit. Genau diese Kette brach.
cat > "$TMP/app.lyx" <<'LYX'
import std.io;
import base;
type TAbl = class extends TBase {
  fn Lauf(): int64   { return self.Text.Length; }
  fn Vorne(): int64  { return self.Text.Vorn; }
  fn Hinter(): int64 { return self.Text.Hinten; }
}
fn main(): int64 {
  var o: TAbl := new TAbl();
  o.Init();
  o.Text.Init();
  Print("Length "); PrintInt(o.Lauf());
  Print(" Vorn "); PrintInt(o.Vorne());
  Print(" Hinten "); PrintInt(o.Hinter());
  PrintLn("");
  return 0;
}
LYX

ERWARTET="Length 4711 Vorn 11 Hinten 22"

bauen() {   # $1 = Zielkennung fuer die Meldung, $2 = --target=... oder leer
  local name="$1" tf="$2"
  if (cd "$ROOT" && timeout 300 "$LYXC" "$TMP/app.lyx" $tf --std-path="$ROOT" \
        -I "$TMP" -o "$TMP/a_$name" >"$TMP/$name.log" 2>&1); then
    return 0
  fi
  return 1
}

# x86_64: die GEGENPROBE. Hier lief es schon vorher; wird es hier rot, ist der
# Fix auf dem IR-Weg nicht die Ursache, sondern ein neuer Fehler.
if bauen x86 ""; then
  got=$( ulimit -c 0; cd "$TMP" && timeout 60 "$TMP/a_x86" 2>/dev/null | tr '\n' ' ' )
  got="${got% }"
  if [ "$got" = "$ERWARTET" ]; then ok "Werte x86_64"
  else bad "Werte x86_64" "'$got' erwartet '$ERWARTET'"; fi
else
  bad "x86_64 uebersetzte nicht" "$(sed -n '1,3p' "$TMP/x86.log" | tr '\n' ' ')"
fi

# lyxos: das gemeldete Ziel. Laeuft hier nicht, also nur uebersetzen -- genau
# das war der Defekt.
if bauen lyxos "--target=lyxos"; then
  ok "lyxos uebersetzt (#2706)"
else
  bad "lyxos uebersetzte nicht" "$(grep -m1 -iE 'error|#2134' "$TMP/lyxos.log" || true)"
fi

# arm64 und riscv64: derselbe IR-Weg, und hier laeuft es wirklich.
for z in arm64 riscv64; do
  case "$z" in
    arm64)   q="$QEMU_ARM64";   tf="--target=arm64" ;;
    riscv64) q="$QEMU_RISCV64"; tf="--target=riscv64" ;;
  esac
  if bauen "$z" "$tf"; then
    if [ -n "$q" ]; then
      got=$( ulimit -c 0; cd "$TMP" && timeout 90 "$q" "$TMP/a_$z" 2>/dev/null | tr '\n' ' ' )
      got="${got% }"
      if [ "$got" = "$ERWARTET" ]; then ok "Werte $z"
      else bad "Werte $z" "'$got' erwartet '$ERWARTET'"; fi
    else
      ok "$z uebersetzt (qemu fehlt)"
    fi
  else
    bad "$z uebersetzte nicht" "$(grep -m1 -iE 'error|#2134' "$TMP/$z.log" || true)"
  fi
done

# Gegenprobe zur BEDINGUNG: ohne Vererbung ging es schon immer. Bleibt dieser
# Fall gruen, waehrend der obere rot ist, liegt es an der Vererbung und nicht
# am Import -- die Unterscheidung ist der halbe Befund.
cat > "$TMP/direkt.lyx" <<'LYX'
import std.io;
import base;
fn main(): int64 {
  var b: TBase := new TBase();
  b.Init();
  b.Text.Init();
  Print("direkt "); PrintInt(b.Text.Length); PrintLn("");
  return 0;
}
LYX
if (cd "$ROOT" && timeout 300 "$LYXC" "$TMP/direkt.lyx" --target=arm64 \
      --std-path="$ROOT" -I "$TMP" -o "$TMP/d.arm" >"$TMP/d.log" 2>&1); then
  ok "ohne Vererbung uebersetzt (war schon vorher gruen)"
else
  bad "ohne Vererbung uebersetzt" "$(grep -m1 -iE 'error|#2134' "$TMP/d.log" || true)"
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
