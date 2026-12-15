#!/usr/bin/env bash
# tests/generics_std_3162_test.sh — #3162: generische Typen in der stdlib.
#
# std.liste (Liste<T>) und std.paar (Paar<A,B>) werden importiert und mit
# Werten benutzt, nicht nur uebersetzt. Gemessen auf x86_64, arm64 und riscv
# (qemu): gleich auf allen dreien UND gleich dem festen Sollwert.
#
# Nicht hier (in #3162 offen, siehe Bericht): Option<T> und Result<T,E>
# (Summentyp, braucht #3164) und Liste<Struct> (Struct-Elemente in Arrays
# liefern ohne Generik schon Muell, vorbestehend).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

lauf() {  # ziel, binary
  case "$1" in
    linux) ( cd "$TMP" && timeout 30 "$2" ) ;;
    arm64) ( cd "$TMP" && timeout 30 "$QEMU_ARM64" "$2" ) ;;
    riscv) ( cd "$TMP" && timeout 30 "$QEMU_RISCV64" "$2" ) ;;
  esac
}

# uebersetze <ziel> <datei> <ausgabe> — Verzeichnis TMP, Bibliothek ueber --std-path
uebersetze() {
  ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" -I . --target="$1" "$2" -o "$3" ) >"$3.log" 2>&1
}

pruefe() {  # name, datei, soll — Ausgabe auf allen Zielen, gleich dem Sollwert
  local t x86aus="" aus rc
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if ! uebersetze "$t" "$2" "$TMP/p"; then
      nok "$1 [$t]: uebersetzt nicht ($(grep -m1 -iE 'error|lyxc:' "$TMP/p.log"))"; continue
    fi
    aus="$(lauf $t "$TMP/p" 2>/dev/null | tr '\n' '|')"; rc=${PIPESTATUS[0]}
    [ "$t" = linux ] && x86aus="$aus"
    if [ "$aus" = "$3" ] && [ "$rc" = 0 ] && [ "$aus" = "$x86aus" ]; then ok "$1 [$t]: [$aus]"
    else nok "$1 [$t]: [$aus] rc=$rc statt [$3] (x86: [$x86aus])"; fi
  done
}

# ── (1) Gegenprobe Liste<int64> gegen ListInt64 ─────────────────────────────
cat > "$TMP/gegenprobe.lyx" <<'EOF'
import std.liste;
import std.list;
fn main(): int64 {
  var l: Liste<int64> := new Liste<int64>();
  l.Init();
  var h: int64 := ListInt64New();
  var s: int64 := 1;
  var i: int64 := 0;
  var diff: int64 := 0;
  while (i < 1000) {
    s := (s * 1103515245 + 12345) % 2147483648;
    var op: int64 := s % 4;
    if (op == 0 || l.Len() == 0) {
      l.Add(s % 1000);
      ListInt64Add(h, s % 1000);
    } else if (op == 1) {
      var k: int64 := s % l.Len();
      l.Setze(k, s % 777);
      ListInt64Set(h, k, s % 777);
    } else {
      var k2: int64 := s % l.Len();
      if (l.Get(k2) != ListInt64Get(h, k2)) { diff += 1; }
    }
    i += 1;
  }
  var sum: int64 := 0;
  var j: int64 := 0;
  while (j < l.Len()) {
    if (l.Get(j) != ListInt64Get(h, j)) { diff += 1; }
    sum += ListInt64Get(h, j);
    j += 1;
  }
  var n1: int64 := l.Len();
  var n2: int64 := ListInt64Len(h);
  PrintLn(StrFromInt(n1));
  PrintLn(StrFromInt(n2));
  PrintLn(StrFromInt(sum));
  PrintLn(StrFromInt(diff));
  return 0;
}
EOF
pruefe "(1) Liste<int64> gegen ListInt64: 1000 Schritte, 0 Abweichungen" gegenprobe.lyx "251|251|109368|0|"

# ── (2) Liste: Wachstum ueber 4 und 8 hinaus, Setze innerhalb ──────────────
cat > "$TMP/grenzen.lyx" <<'EOF'
import std.liste;
fn main(): int64 {
  var l: Liste<int64> := new Liste<int64>();
  l.Init();
  var i: int64 := 0;
  while (i < 10) { l.Add(i * 3); i += 1; }
  l.Setze(2, 77);
  var n: int64 := l.Len();
  var g2: int64 := l.Get(2);
  var g9: int64 := l.Get(9);
  PrintLn(StrFromInt(n));
  PrintLn(StrFromInt(g2));
  PrintLn(StrFromInt(g9));
  return 0;
}
EOF
pruefe "(2) Liste<int64>: Wachstum ueber 4 und 8, Setze innerhalb" grenzen.lyx "10|77|27|"

# ── (2b) Liste: Get ausserhalb bricht laut ab (Meldung, rc 1), nicht still ──
cat > "$TMP/ausserhalb.lyx" <<'EOF'
import std.liste;
fn main(): int64 {
  var l: Liste<int64> := new Liste<int64>();
  l.Init();
  l.Add(5);
  var g: int64 := l.Get(1);
  PrintLn(StrFromInt(g));
  return 0;
}
EOF
for t in linux arm64 riscv; do
  rm -f "$TMP/p"
  if ! uebersetze "$t" ausserhalb.lyx "$TMP/p"; then nok "(2b) Get ausserhalb [$t]: uebersetzt nicht"; continue; fi
  aus="$(lauf $t "$TMP/p" 2>/dev/null)"; lauf $t "$TMP/p" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 1 ] && [ "$aus" = "Liste.Get: Index ausserhalb der Liste" ]; then ok "(2b) Get ausserhalb [$t]: laut, rc=1"
  else nok "(2b) Get ausserhalb [$t]: rc=$rc [$aus]"; fi
done

# ── (3) Liste<f64>: Gleitkommaelemente ──────────────────────────────────────
cat > "$TMP/fliste.lyx" <<'EOF'
import std.liste;
fn main(): int64 {
  var l: Liste<f64> := new Liste<f64>();
  l.Init();
  l.Add(1.5);
  l.Add(2.5);
  var g: f64 := l.Get(1);
  var n: int64 := l.Len();
  var d: int64 := (g * 2.0) as int64;
  PrintLn(StrFromInt(d));
  PrintLn(StrFromInt(n));
  return 0;
}
EOF
pruefe "(3) Liste<f64>" fliste.lyx "5|2|"

# ── (2c) Setze ausserhalb bricht laut ab (Meldung, rc 1) ────────────────────
cat > "$TMP/setze_aus.lyx" <<'EOF'
import std.liste;
fn main(): int64 {
  var l: Liste<int64> := new Liste<int64>();
  l.Init();
  l.Add(5);
  l.Setze(3, 1);
  PrintLn("nicht erreicht");
  return 0;
}
EOF
for t in linux arm64 riscv; do
  rm -f "$TMP/p"
  if ! uebersetze "$t" setze_aus.lyx "$TMP/p"; then nok "(2c) Setze ausserhalb [$t]: uebersetzt nicht"; continue; fi
  aus="$(lauf $t "$TMP/p" 2>/dev/null)"; lauf $t "$TMP/p" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 1 ] && [ "$aus" = "Liste.Setze: Index ausserhalb der Liste" ]; then ok "(2c) Setze ausserhalb [$t]: laut, rc=1"
  else nok "(2c) Setze ausserhalb [$t]: rc=$rc [$aus]"; fi
done

# ── (2d) Liste<Knoten> mit einer gleichnamigen Wurzel-Variablen (#3160 gegen #3162)
# Die Vorlage hat lokale `i` und `a`; die Wurzel hat eine globale `i`. Ohne die
# Ausnahme fuer Namen, die die Vorlage selbst deklariert, wuerde die Pruefung
# der Wurzel-Deklaration fehlschlagen (falsche Abweisung).
cat > "$TMP/knoten.lyx" <<'EOF'
import std.liste;
type Knoten = class { w: int64; };
var i: int64 := 0;
fn main(): int64 {
  var l: Liste<Knoten> := new Liste<Knoten>();
  l.Init();
  var j: int64 := 0;
  while (j < 3) { var k: Knoten := new Knoten(); k.w := j + 10; l.Add(k); j += 1; }
  var g: Knoten := l.Get(1);
  PrintLn(StrFromInt(g.w));
  return 0;
}
EOF
pruefe "(2d) Liste<Knoten> bei gleichnamiger Wurzel-Variable" knoten.lyx "11|"

# ── (4) Paar<A,B> mit Zahlen, Gleitkomma und eigenem Struct ─────────────────
cat > "$TMP/paar.lyx" <<'EOF'
import std.paar;
type Punkt = struct { x: int64; y: f64; };
fn main(): int64 {
  var pa: Paar<int64, f64> := new Paar<int64, f64>();
  pa.a := 4;
  pa.b := 1.5;
  var pa2: int64 := (pa.b * 2.0) as int64;
  PrintLn(StrFromInt(pa.a));
  PrintLn(StrFromInt(pa2));
  var pp: Paar<Punkt, int64> := new Paar<Punkt, int64>();
  var p: Punkt;
  p.x := 3;
  p.y := 2.5;
  pp.a := p;
  pp.b := 9;
  var y2: int64 := (pp.a.y * 2.0) as int64;
  PrintLn(StrFromInt(pp.a.x));
  PrintLn(StrFromInt(pp.b));
  PrintLn(StrFromInt(y2));
  return 0;
}
EOF
pruefe "(4) Paar<int64,f64> und Paar<Punkt,int64>" paar.lyx "4|3|3|9|5|"

# ── (5) Option<T> und Result<T,E> als generische Structs (#3162) ────────────
# Beide Zweige je Typ: gesetzt/leer, Erfolg/Fehler. Typargumente sind Skalare
# (int64, f64); Struct-Typargumente nur als Feld, nicht als Array-Element.
cat > "$TMP/optres.lyx" <<'EOF'
import std.option;
import std.ergebnis;
fn main(): int64 {
  var o: Option<int64> := new Option<int64>();
  o.Some(42);
  PrintLn(StrFromInt(o.IstSome()));
  PrintLn(StrFromInt(o.UnwrapOr(9)));
  o.None();
  PrintLn(StrFromInt(o.IstSome()));
  PrintLn(StrFromInt(o.UnwrapOr(9)));
  var r: Result<int64, int64> := new Result<int64, int64>();
  r.Ok(5);
  PrintLn(StrFromInt(r.IstOk()));
  PrintLn(StrFromInt(r.Unwrap()));
  var r2: Result<int64, int64> := new Result<int64, int64>();
  r2.Err(7);
  PrintLn(StrFromInt(r2.IstOk()));
  PrintLn(StrFromInt(r2.UnwrapFehler()));
  PrintLn(StrFromInt(r2.UnwrapOr(3)));
  return 0;
}
EOF
pruefe "(5a) Option<int64>/Result<int64,int64>: beide Zweige" optres.lyx "1|42|0|9|1|5|0|7|3|"

cat > "$TMP/optf.lyx" <<'EOF'
import std.option;
import std.ergebnis;
fn main(): int64 {
  var o: Option<f64> := new Option<f64>();
  o.Some(2.5);
  var g: f64 := o.Unwrap();
  var d: int64 := (g * 2.0) as int64;
  PrintLn(StrFromInt(d));
  var r: Result<f64, int64> := new Result<f64, int64>();
  r.Err(4);
  var f: f64 := r.UnwrapOr(1.5);
  var e: int64 := (f * 4.0) as int64;
  PrintLn(StrFromInt(e));
  return 0;
}
EOF
pruefe "(5b) Option<f64>/Result<f64,int64>: Gleitkomma-Wert und Fallback" optf.lyx "5|6|"

# Unwrap ohne Wert bricht laut ab (Meldung, rc 1), nicht still mit Muell.
for fall in "Option.Unwrap: kein Wert|import std.option;\nfn main(): int64 { var o: Option<int64> := new Option<int64>(); PrintLn(StrFromInt(o.Unwrap())); return 0; }" "Result.Unwrap: Fehlerzweig|import std.ergebnis;\nfn main(): int64 { var r: Result<int64, int64> := new Result<int64, int64>(); r.Err(1); PrintLn(StrFromInt(r.Unwrap())); return 0; }"; do
  msg="${fall%%|*}"; prog="${fall#*|}"
  printf "$prog\n" > "$TMP/unwrap_laut.lyx"
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if ! uebersetze "$t" unwrap_laut.lyx "$TMP/p"; then nok "(5c) $msg [$t]: uebersetzt nicht"; continue; fi
    aus="$(lauf $t "$TMP/p" 2>/dev/null)"; lauf $t "$TMP/p" >/dev/null 2>&1; rc=$?
    if [ "$rc" = 1 ] && [ "$aus" = "$msg" ]; then ok "(5c) $msg [$t]: laut, rc=1"
    else nok "(5c) $msg [$t]: rc=$rc [$aus]"; fi
  done
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
